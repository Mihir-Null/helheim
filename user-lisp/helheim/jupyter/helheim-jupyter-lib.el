;;; helheim-jupyter-lib.el -*- lexical-binding: t -*-
;;; Commentary:
;;
;; Helpers for `helheim-jupyter'.
;;
;;; Code:

(declare-function org-babel-get-src-block-info "ob-core")
(declare-function org-babel-where-is-src-block-result "ob-core")
(declare-function org-babel-result-end "ob-core")
(declare-function org-babel-jupyter-language-p "ob-jupyter")
(declare-function org-babel-jupyter-make-local-aliases "ob-jupyter")
(declare-function org-link-preview-region "ol")
(declare-function org-display-inline-images "org")
(declare-function org-element-property "org-element-ast")
(declare-function org-element-put-property "org-element-ast")
(declare-function org-element-type "org-element-ast")
(declare-function org-element-at-point "org-element")

(defvar jupyter-executable)

;;;###autoload
(defun +jupyter-org-results-drawer-pre-blank-a (drawer)
  "Give DRAWER, a RESULTS drawer from emacs-jupyter, a :pre-blank of 0.
Filter-return advice for `jupyter-org-results-drawer'.  Org 10 writes a
drawer with (make-string PRE-BLANK ?\\n), so a drawer without :pre-blank
fails with (wrong-type-argument wholenump nil): any block whose result
goes in a drawer (a plot, mixed output) errors.  emacs-jupyter does not
set the property."
  (unless (org-element-property :pre-blank drawer)
    (org-element-put-property drawer :pre-blank 0))
  drawer)

;;;###autoload
(defun +jupyter-load-org-latex-preview-a (&rest _)
  "Load org-latex-preview, where Org has it, before rendering LaTeX.
Before advice for `jupyter-insert-latex', which reads
`org-preview-latex-default-process': on Org 10 only org-latex-preview
defines it.  Loading it along with jupyter-mime instead would load Org
while jupyter-repl is still loading, and ob-jupyter requires jupyter-repl."
  (require 'org-latex-preview nil t))

;;;###autoload
(defun +jupyter-org-make-local-aliases-h ()
  "Define the `jupyter-LANG' Org Babel languages, if Jupyter is installed.
Replaces `org-babel-jupyter-make-local-aliases' on `org-mode-hook'.  That
function runs `jupyter kernelspec list', and without a `jupyter' program
it reports an error in every new Org buffer.  This one does nothing until
`jupyter-executable' is on PATH, for example once a virtual environment
is activated."
  (when (executable-find jupyter-executable)
    (org-babel-jupyter-make-local-aliases)))

;;;###autoload
(defun +jupyter-org-show-result-images-h ()
  "Show the images in the results of the Jupyter source block at point.
Meant for `org-babel-after-execute-hook', which emacs-jupyter also runs
when an asynchronous block finishes.  Blocks in other languages are left
alone, and so are inline blocks: their result is a macro on the same line,
not a region that could hold an image."
  (when-let* (((memq (org-element-type (org-element-at-point))
                     '(src-block babel-call)))
              (info (org-babel-get-src-block-info 'no-eval))
              ((org-babel-jupyter-language-p (car info)))
              (beg (org-babel-where-is-src-block-result)))
    (save-excursion
      ;; Like `org-babel-remove-result': the result starts on the line
      ;; after the #+RESULTS: keyword.
      (goto-char beg)
      (forward-line)
      (let ((end (org-babel-result-end)))
        (if (fboundp 'org-link-preview-region)       ; Org 9.8+
            (org-link-preview-region nil t beg end)
          (org-display-inline-images nil t beg end))))))

;;; .
(provide 'helheim-jupyter-lib)
;;; helheim-jupyter-lib.el ends here
