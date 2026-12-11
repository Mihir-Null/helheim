;;; helheim-snippets-lib.el -*- lexical-binding: t -*-
;;; Code:

(require 'yasnippet-capf)
(declare-function cape-wrap-trigger "cape")
(defvar helheim-snippets-trigger)

;;;###autoload
(defun helheim-yas-capf ()
  "Complete the snippet key before point.
For the general completion menu: it answers only when a word stands
before point, like `yasnippet-capf'."
  (yasnippet-capf))

(defun helheim-yas--list-capf ()
  "Complete a snippet key before point, or list every snippet.
`yasnippet-capf' answers only when a word character stands before
point.  An empty prefix gets the same table over a zero-width region,
so the popup that opens right after the trigger character shows the
whole snippet list of the current major mode."
  (or (yasnippet-capf)
      `(,(point) ,(point)
        ,(completion-table-with-cache
          (lambda (input) (yasnippet-capf-candidates input)))
        ,@yasnippet-capf--properties)))

;;;###autoload
(defun helheim-yas-trigger-capf ()
  "Complete a snippet key typed after `helheim-snippets-trigger'.
With the default trigger, a slash: the slash has to open a word, i.e.
stand at the beginning of the line or after a space or a tab.  A slash
inside a path like \"src/main\", a division like \"a/b\" and the \"//\"
of a comment do not trigger."
  (when-let* ((trigger helheim-snippets-trigger)
              (pos (save-excursion
                     (search-backward (char-to-string trigger) (pos-bol) t)))
              ((or (= pos (pos-bol))
                   (memq (char-before pos) '(?\s ?\t)))))
    (cape-wrap-trigger #'helheim-yas--list-capf trigger)))

;;; .
;; Its own feature: with (provide 'helheim-snippets '(lib)), autoloading
;; a function above would make a later (require 'helheim-snippets) do nothing.
(provide 'helheim-snippets-lib)
;;; helheim-snippets-lib.el ends here
