;;; fill-paragraph.el -*- lexical-binding: t -*-
;;; Commentary:
;;
;; `+flex-fill-paragraph': fill the paragraph, and when repeated widen the
;; fill column step by step until the paragraph changes.  See README.org.
;;
;; Inspired with:
;; https://github.com/alphapapa/unpackaged.el#flexibly-fillunfill-paragraphs
;;
;;; Code:

(eval-when-compile (require 'cl-lib))
(require 'hel-lib)

;; This file loads on the first use of one of its commands.  Until then
;; these two lines let `customize-group' find the group, and show it under
;; `helheim'.
;;;###autoload (custom-add-load 'helheim "fill-paragraph")
;;;###autoload (custom-add-load 'helheim-fill-paragraph "fill-paragraph")
(defgroup helheim-fill-paragraph nil
  "Fill a paragraph to a growing width."
  :group 'helheim
  :prefix "+flex-fill-paragraph-")

(defcustom +flex-fill-paragraph-max-extra 100
  "How far `+flex-fill-paragraph' may widen the fill column.
The number of columns beyond the last used fill column that are tried
on one repetition of the command.  When no wider column changes the
paragraph, the command starts again from `fill-column'."
  :type 'natnum
  :group 'helheim-fill-paragraph)

(defcustom +flex-fill-paragraph-verbose t
  "Non-nil means `+flex-fill-paragraph' reports the fill column it used."
  :type 'boolean
  :group 'helheim-fill-paragraph)

(defvar +flex-fill-paragraph-column nil
  "Last fill column used in command `+flex-fill-paragraph'.")

;;;###autoload
(defun +flex-fill-paragraph (&optional _justify)
  "Fill paragraph, incrementing fill column to cause a change when repeated.
The global value of `fill-column' is not modified; it is only bound around
calls to `fill-paragraph'.

When called for the first time in a sequence, unfill to the default
`fill-column'.

When called repeatedly, increase `fill-column' until filling changes.

The search for the next width stops after `+flex-fill-paragraph-max-extra'
columns.  With \\[universal-argument] justify paragraph, as
`fill-paragraph' does."
  (interactive "P")
  (let ((fill-column (if (equal last-command this-command)
                         (or (+flex-fill-paragraph--next-fill-column)
                             fill-column)
                       fill-column)))
    (setq +flex-fill-paragraph-column fill-column)
    (call-interactively #'fill-paragraph)
    (when +flex-fill-paragraph-verbose
      (message "Fill column: %s" fill-column))))

(defun +flex-fill-paragraph--next-fill-column ()
  "Return next `fill-column' value."
  (let* ((point (point))
         (region (hel-region))
         (source-buffer (current-buffer))
         (mode major-mode)
         (fill-column (or +flex-fill-paragraph-column fill-column))
         (old-fill-column fill-column)
         (hash (buffer-hash)))
    (with-temp-buffer
      (delay-mode-hooks
        (funcall mode))
      (setq-local fill-column old-fill-column)
      (insert-buffer-substring source-buffer)
      (if region
          (apply #'hel-set-region region)
        (goto-char point))
      (catch 'break
        (while (and (fill-paragraph nil region)
                    (string= hash (buffer-hash)))
          (if (< +flex-fill-paragraph-max-extra
                 (- fill-column old-fill-column))
              (throw 'break nil)
            (cl-incf fill-column)))
        fill-column))))

(provide 'fill-paragraph)
;;; fill-paragraph.el ends here
