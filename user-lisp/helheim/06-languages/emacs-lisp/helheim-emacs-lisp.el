;;; helheim-emacs-lisp.el         -*- lexical-binding: t; no-byte-compile: t -*-
;;; Code:

(require 'hel)

;;; Options

(defgroup helheim-emacs-lisp nil
  "Helheim's setup for Emacs Lisp."
  :group 'helheim
  :prefix "helheim-elisp-")

(defcustom helheim-elisp-flymake 'auto
  "Whether Emacs Lisp files are checked with Flymake.
`auto'  when the helheim-eglot module is loaded, that is, in the profile
        that shows diagnostics with Flymake;
t       always;
nil     never.
Only buffers that visit a file are checked.  The checks are the byte
compiler and, see `helheim-elisp-flymake-checkdoc', Checkdoc."
  :type '(choice (const :tag "With helheim-eglot" auto)
                 (const :tag "Always" t)
                 (const :tag "Never" nil))
  :group 'helheim-emacs-lisp)

(defcustom helheim-elisp-flymake-checkdoc t
  "Non-nil means Flymake also reports Checkdoc's remarks on docstrings.
Set it to nil if they are noise in files that are not libraries, such as
your init file.  It can be set per directory or file."
  :type 'boolean
  :safe #'booleanp
  :group 'helheim-emacs-lisp)

;;; Keybindings

(setup elisp-mode
  (:keymap (emacs-lisp-mode-map
            lisp-interaction-mode-map)
    (:bind
      "C-c e"   '("eval" . helheim-elisp-eval-map)) ;; <leader>
    (:bind :state normal
      ", e"     '("eval" . helheim-elisp-eval-map) ;; <localleader>
      "K"       'helpful-at-point ;; after Vim
      "M"       'helpful-at-point
      "g d"     '("Find definition" . helheim-elisp-find-definitions)
      "C-w g d" '("Find definition other window" . helheim-elisp-find-definitions-other-window))))

(defvar-keymap helheim-elisp-eval-map
  :prefix 'helheim-elisp-eval-map
  "e"   '("eval sexp before cursor" . pp-eval-last-sexp)
  "f"   'eval-defun
  "r"   '("eval region or buffer" . elisp-eval-region-or-buffer) ; "C-c C-e"
  "b"   'eval-buffer
  "B"   '("byte compile buffer" . elisp-byte-compile-buffer)
  ;; "m"   'macrostep-expand
  "m"   '("macroexpand in place form after cursor" . emacs-lisp-macroexpand)
  "p"   '("macroexpand form before cursor" . pp-macroexpand-last-sexp)
  "RET" 'eval-print-last-sexp)

(setup lisp-mode
  (:keymap lisp-data-mode-map
    (:bind :state normal
      "K"   'helpful-at-point
      "M"   'helpful-at-point)))

(hel-keymap-global-set "<remap> <eval-expression>" 'pp-eval-expression)

;;; Config

(setup paredit
  (:install paredit :host github :repo "emacsmirror/paredit"))

(setup hel-paredit
  (:install hel-paredit :host github :repo "helheim-emacs/hel-paredit")
  (:require t)
  (:hook (emacs-lisp-mode-hook
          lisp-data-mode-hook) hel-paredit-mode))

;; ;; Treat `-' char as part of the word on `w', `e', `b', motions.
;; (modify-syntax-entry ?- "w" emacs-lisp-mode-syntax-table)
;; (modify-syntax-entry ?_ "w" emacs-lisp-mode-syntax-table)

(add-hook 'emacs-lisp-mode-hook (lambda () (setq-local tab-width 8)))

(defun helheim-elisp-flymake-p ()
  "Return non-nil if `helheim-elisp-flymake' asks to check this buffer."
  (and buffer-file-name
       (pcase helheim-elisp-flymake
         ('auto (featurep 'helheim-eglot))
         (value value))
       t))

(defun helheim-elisp-enable-flymake ()
  "Check a file-visiting Emacs Lisp buffer with Flymake.
See `helheim-elisp-flymake' and `helheim-elisp-flymake-checkdoc'."
  (when (helheim-elisp-flymake-p)
    ;; Let the byte compiler resolve the same installed libraries as Emacs.
    (setq-local elisp-flymake-byte-compile-load-path
                (append elisp-flymake-byte-compile-load-path (remq nil load-path)))
    ;; The mode hook runs before file and directory variables are in.
    (add-hook 'hack-local-variables-hook #'helheim-elisp--apply-checkdoc-option
              nil t)
    (helheim-elisp--apply-checkdoc-option)
    (flymake-mode 1)))

(defun helheim-elisp--apply-checkdoc-option ()
  "Take Checkdoc out of this buffer's Flymake checks if the user said so."
  (unless helheim-elisp-flymake-checkdoc
    (remove-hook 'flymake-diagnostic-functions #'elisp-flymake-checkdoc t)))

(add-hook 'emacs-lisp-mode-hook #'helheim-elisp-enable-flymake)

(add-to-list 'display-buffer-alist
             `(,(rx string-start
                    (or "*Pp Eval Output*" "*Pp Macroexpand Output*")
                    string-end)
               (display-buffer-use-some-window display-buffer-pop-up-window)
               (inhibit-same-window . t)
               (body-function . select-window)))

(setup elisp-demos
  (:install t)
  (:after helpful)
  (advice-add 'describe-function-1 :after #'elisp-demos-advice-describe-function-1)
  (advice-add 'helpful-update      :after #'elisp-demos-advice-helpful-update))

;; Extra highlighting
(setup highlight-defined
  (:install t)
  ;; (setopt highlight-defined-face-use-itself t)
  (:hook (emacs-lisp-mode-hook help-mode-hook)))

;; `elisp-refs-function'
;; `elisp-refs-macro'
;; `elisp-refs-symbol'
;; `elisp-refs-special'
;; `elisp-refs-variable'
(setup elisp-refs
  ;; (:install t) ;; installed as dependency of `helpful'
  (:after-load
    (:keymap elisp-refs-mode-map
      (:bind
        "C-j" 'elisp-refs-next-match
        "C-k" 'elisp-refs-prev-match
        "n"   'elisp-refs-next-match
        "N"   'elisp-refs-prev-match
        "o"   'elisp-refs-visit-match-other-window)))
  ;;
  (hel-advice-add 'elisp-refs-visit-match :around #'hel-jump-command-a)
  (hel-advice-add 'elisp-refs-next-match  :around #'hel-jump-command-a)
  (hel-advice-add 'elisp-refs-prev-match  :around #'hel-jump-command-a))

(setup edebug
  (:setopt edebug-print-length 10
           edebug-print-level 3))

;;;; Go to definition

(setup elisp-def (:install t))

(defun helheim-elisp-find-definitions ()
  "Try `elisp-def', on fail try other xref backends."
  (interactive)
  (deactivate-mark)
  (or (ignore-errors (call-interactively 'elisp-def))
      (call-interactively 'helheim-xref-find-definitions))
  (setq disable-point-adjustment t))

(defun helheim-elisp-find-definitions-other-window ()
  (interactive)
  (other-window-prefix)
  (helheim-elisp-find-definitions))

(hel-advice-add 'helheim-elisp-find-definitions :around #'hel-jump-command-a)
(hel-advice-add 'helheim-elisp-find-definitions-other-window :around #'hel-jump-command-a)

;;; .
(provide 'helheim-emacs-lisp)
;;; helheim-emacs-lisp.el ends here
