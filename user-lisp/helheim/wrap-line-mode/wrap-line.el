;;; wrap-line.el                                      -*- lexical-binding: t -*-
;;; Commentary:
;;
;; This module defines `+wrap-line-mode' — a minor-mode, which visually
;; wraps long lines at `fill-column' in the buffer without modifying the
;; buffer content.
;;
;; Turning the mode off puts `auto-fill-mode', `visual-line-mode',
;; `visual-fill-column-mode' and `adaptive-wrap-prefix-mode' back the way
;; they were before it was turned on.
;;
;;; Customization

;; This file loads on the first use of one of its commands.  Until then
;; these two lines let `customize-group' find the group, and show it under
;; `helheim'.
;;;###autoload (custom-add-load 'helheim "wrap-line")
;;;###autoload (custom-add-load 'helheim-wrap-line "wrap-line")
(defgroup helheim-wrap-line nil
  "Visually wrap long lines at the fill column."
  :group 'helheim
  :prefix "+wrap-line-")

(defcustom +wrap-line-extra-indent 'double
  "The amount of extra indentation for wrapped code lines.

`double'    indent by twice the major-mode indentation
`single'    indent by the major-mode indentation
integer   indent (or dedent if negative) by this fixed amount
nil       no extra indentation

The major-mode indentation comes from `+wrap-line-indent-function'.
Lines inside comments and strings, and all lines in the modes listed in
`+wrap-line-text-modes', get no extra indentation."
  :type '(choice (const :tag "Double indentation" double)
                 (const :tag "Single indentation" single)
                 (integer :tag "Fixed number of columns")
                 (const :tag "None" nil))
  :group 'helheim-wrap-line)

(defcustom +wrap-line-width nil
  "Width in columns at which `+wrap-line-mode' wraps lines.
nil means do not touch `visual-fill-column-width', so lines wrap at
`fill-column' unless something else set that variable."
  :type '(choice (const :tag "Use `fill-column'" nil)
                 (natnum :tag "Columns"))
  :group 'helheim-wrap-line)

(defcustom +wrap-line-ignored-modes '(fundamental-mode
                                      so-long-mode)
  "Major-modes where `+global-wrap-line-mode' should not enable `+wrap-line-mode'.
Modes derived from the listed ones are ignored as well."
  :type '(repeat symbol)
  :group 'helheim-wrap-line)

(defcustom +wrap-line-visual-modes '(org-mode)
  "Major-modes where `+wrap-line-mode' should not use `adaptive-wrap-prefix-mode'.
Modes derived from the listed ones are included."
  :type '(repeat symbol)
  :group 'helheim-wrap-line)

(defcustom +wrap-line-text-modes '(text-mode
                                   markdown-mode markdown-view-mode
                                   gfm-mode gfm-view-mode
                                   rst-mode
                                   latex-mode LaTeX-mode)
  "Major-modes where `+wrap-line-mode' should not provide extra indentation.
Modes derived from the listed ones are included."
  :type '(repeat symbol)
  :group 'helheim-wrap-line)

(defcustom +wrap-line-indent-variables
  '((c-ts-base-mode . c-ts-mode-indent-offset)
    (c-mode . c-basic-offset)
    (c++-mode . c-basic-offset)
    (java-mode . c-basic-offset)
    (java-ts-mode . java-ts-mode-indent-offset)
    (python-base-mode . python-indent-offset)
    (js-base-mode . js-indent-level)
    (typescript-ts-base-mode . typescript-ts-mode-indent-offset)
    (json-ts-mode . json-ts-mode-indent-offset)
    (css-base-mode . css-indent-offset)
    (sh-base-mode . sh-basic-offset)
    (rust-ts-mode . rust-ts-mode-indent-offset)
    (go-ts-mode . go-ts-mode-indent-offset)
    (lua-ts-mode . lua-ts-indent-offset)
    (ruby-base-mode . ruby-indent-level)
    (nix-ts-mode . nix-ts-mode-indent-offset)
    (typst-ts-mode . typst-ts-indent-offset)
    (lisp-data-mode . lisp-body-indent))
  "Alist of (MAJOR-MODE . VARIABLE) holding the indentation step of a mode.
`+wrap-line-default-indent' uses the first entry whose MAJOR-MODE the
current major mode is, or derives from, and whose VARIABLE holds an
integer.  Other modes use `standard-indent'."
  :type '(alist :key-type (symbol :tag "Major mode")
                :value-type (symbol :tag "Indentation variable"))
  :group 'helheim-wrap-line)

(defcustom +wrap-line-indent-function #'+wrap-line-default-indent
  "Function that returns the indentation step of the current buffer.
It is called with no arguments in the buffer being wrapped and should
return a number of columns, or nil for none.  `+wrap-line-extra-indent'
says how the result is used."
  :type 'function
  :group 'helheim-wrap-line)

;;; Code

(declare-function hel-comment-at-pos-p "hel-lib")
(declare-function hel-string-at-pos-p "hel-lib")
(declare-function visual-fill-column-mode "ext:visual-fill-column")
(declare-function adaptive-wrap-prefix-mode "ext:adaptive-wrap")
(defvar visual-fill-column-mode)
(defvar visual-fill-column-width)
(defvar adaptive-wrap-prefix-mode)
(defvar adaptive-wrap-extra-indent)

(defvar-local +wrap-line--major-mode-is-text nil)

(defvar-local +wrap-line--saved-state nil
  "What `+wrap-line-mode' changed in this buffer, as an alist.
The keys are `auto-fill', `visual-line', `visual-fill-column' and
`adaptive-wrap' with the state each mode had before `+wrap-line-mode'
was enabled, and `width' with the former local value of
`visual-fill-column-width' when `+wrap-line-width' replaced it.")

(defun +wrap-line--mode-in-p (modes)
  "Return non-nil if the current major mode is, or derives from, one of MODES."
  (and modes (apply #'derived-mode-p modes)))

(defun +wrap-line-default-indent ()
  "Return the indentation step of the current major mode.
See `+wrap-line-indent-variables'."
  (or (seq-some (lambda (entry)
                  (let ((variable (cdr entry)))
                    (and (derived-mode-p (car entry))
                         (boundp variable)
                         (integerp (symbol-value variable))
                         (symbol-value variable))))
                +wrap-line-indent-variables)
      standard-indent))

;;;###autoload
(define-minor-mode +wrap-line-mode
  "Wrap long lines in the buffer with language-aware indentation.

This mode configures `adaptive-wrap', `visual-line-mode' and
`visual-fill-column-mode' to wrap long lines without modifying the buffer
content. This is useful when dealing with legacy code which contains
gratuitously long lines, or running emacs on your wrist-phone.

Wrapped lines will be indented to match the preceding line. In code buffers,
lines which are not inside a string or comment will have additional indentation
according to the configuration of `+wrap-line-extra-indent'.

While the mode is on, `auto-fill-mode' is off.  Turning the mode off
restores it and the visual modes to their previous state."
  :init-value nil
  :group 'helheim-wrap-line
  (if +wrap-line-mode
      (let ((adaptive (not (+wrap-line--mode-in-p +wrap-line-visual-modes))))
        ;; Enabling twice must not overwrite the state saved the first time.
        (unless +wrap-line--saved-state
          (setq +wrap-line--saved-state
                `((auto-fill . ,(and auto-fill-function t))
                  (visual-line . ,(bound-and-true-p visual-line-mode))
                  (visual-fill-column
                   . ,(bound-and-true-p visual-fill-column-mode))
                  (adaptive-wrap
                   . ,(if adaptive
                          (bound-and-true-p adaptive-wrap-prefix-mode)
                        'untouched))
                  ,@(when +wrap-line-width
                      `((width . ,(and (local-variable-p
                                        'visual-fill-column-width)
                                       (list visual-fill-column-width))))))))
        (setq +wrap-line--major-mode-is-text
              (+wrap-line--mode-in-p +wrap-line-text-modes))
        (when +wrap-line-width
          (setq-local visual-fill-column-width +wrap-line-width))
        (visual-line-mode 1)
        (visual-fill-column-mode 1)
        (auto-fill-mode -1)
        (when adaptive
          ;; The advice stays for good: it does nothing in buffers where
          ;; `+wrap-line-mode' is off.
          (advice-add 'adaptive-wrap-fill-context-prefix :around
                      #'+wrap-line--adjust-extra-indent-a)
          (adaptive-wrap-prefix-mode 1)))
    ;; else
    (let ((state +wrap-line--saved-state))
      (setq +wrap-line--saved-state nil)
      ;; STATE is nil when a major mode change has already killed the
      ;; local variables.  Then just make sure the visual modes are off.
      (unless (alist-get 'visual-line state)
        (visual-line-mode -1))
      (unless (alist-get 'visual-fill-column state)
        (when (bound-and-true-p visual-fill-column-mode)
          (visual-fill-column-mode -1)))
      (unless (alist-get 'adaptive-wrap state)
        (when (bound-and-true-p adaptive-wrap-prefix-mode)
          (adaptive-wrap-prefix-mode -1)))
      (when-let* ((width (assq 'width state)))
        (if (cdr width)
            (setq-local visual-fill-column-width (cadr width))
          (kill-local-variable 'visual-fill-column-width)))
      (when (alist-get 'auto-fill state)
        (auto-fill-mode 1)))))

;;;###autoload
(define-globalized-minor-mode +global-wrap-line-mode +wrap-line-mode
  +wrap-line--initialize
  :group 'helheim-wrap-line)

(defun +wrap-line--initialize ()
  "Turn on `+wrap-line-mode' in current buffer if appropriate."
  (unless (or (eq 'special (get major-mode 'mode-class))
              (+wrap-line--mode-in-p +wrap-line-ignored-modes))
    (+wrap-line-mode 1)))

(defun +wrap-line--adjust-extra-indent-a (fn beg end)
  "Contextually adjust extra wrap-line indentation.
Around advice for `adaptive-wrap-fill-context-prefix' (FN BEG END).  It
changes nothing in buffers where `+wrap-line-mode' is off."
  (if (bound-and-true-p +wrap-line-mode)
      (let ((adaptive-wrap-extra-indent (+wrap-line--calc-extra-indent beg)))
        (funcall fn beg end))
    (funcall fn beg end)))

(defun +wrap-line--calc-extra-indent (position)
  "Calculate extra wrap-line indentation at POSITION."
  (if (or (null +wrap-line-extra-indent)
          +wrap-line--major-mode-is-text
          (hel-comment-at-pos-p position)
          (hel-string-at-pos-p position))
      0
    (pcase +wrap-line-extra-indent
      ((and (pred integerp) fixed) fixed)
      ((or 'double 'single)
       (let ((step (ignore-errors (funcall +wrap-line-indent-function))))
         (if (integerp step)
             (if (eq +wrap-line-extra-indent 'double) (* 2 step) step)
           0)))
      (_ 0))))

;;; .
(provide 'wrap-line)
;;; wrap-line.el ends here
