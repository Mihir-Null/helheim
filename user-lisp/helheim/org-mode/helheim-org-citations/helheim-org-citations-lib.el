;;; helheim-org-citations-lib.el -*- lexical-binding: t -*-
;;; Commentary:
;;
;; The menu of `helheim-org-citations'.
;;
;;; Code:

(require 'transient)

(defun helheim-org-citations--org-node-p ()
  "Non-nil when citar-org-node is loaded, for its menu entries."
  (featurep 'citar-org-node))

;; The keys repeat those of `helheim-org-citations-map' and of the ", i"
;; insert map, so the menu also teaches them.
;;;###autoload (autoload 'helheim-org-citations-menu "helheim-org-citations-lib" nil t)
(transient-define-prefix helheim-org-citations-menu ()
  "Menu of reference commands: open and insert."
  [["Open reference"
    ("p" "reference" citar-open)
    ("f" "files" citar-open-files)
    ("n" "notes" citar-open-notes)
    ("l" "links" citar-open-links)
    ("e" "bibliography entry" citar-open-entry)
    ("o" "node's references" citar-org-node-open-resource
     :if helheim-org-citations--org-node-p)]
   ["Insert"
    ("c" "citation" org-cite-insert :if-derived org-mode)
    ("r" "formatted reference" citar-insert-reference)
    ("R" "add reference to node" citar-org-node-add-refs
     :if helheim-org-citations--org-node-p)]]
  (interactive)
  ;; Transient refuses to open a menu that names an undefined command.
  (require 'citar)
  (transient-setup 'helheim-org-citations-menu))

;;; .
(provide 'helheim-org-citations-lib)
;;; helheim-org-citations-lib.el ends here
