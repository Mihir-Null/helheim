;;; helheim-org-press.el         -*- lexical-binding: t; no-byte-compile: t -*-
;;; Commentary:
;;
;; Publish Org projects with the built-in `ox-publish', discovered per
;; `project.el' project. A project opts in with a "publish.el" file in its
;; root, which holds specs shaped like `org-publish-project-alist' and is
;; read as data, never evaluated. See README.org and helheim-org-press-lib.el.
;;
;; All commands are autoloaded from helheim-org-press-lib.el.
;;
;; Native `org-publish' configuration still works: specs from
;; `org-publish-project-alist' remain visible to every command here.
;;
;;; Code:

;;;; Keys

(defvar-keymap helheim-org-press-map
  :doc "Commands for publishing Org projects."
  :prefix 'helheim-org-press-map
  "p"  '("publish project" . helheim-org-press-publish)
  "a"  '("publish all" . helheim-org-press-publish-all)
  "f"  '("publish file" . helheim-org-press-publish-current-file)
  "v"  '("preview in browser" . helheim-org-press-preview)
  "c"  '("edit publish.el" . helheim-org-press-find-config))

;; <leader> p P
(with-eval-after-load 'project
  (keymap-set project-prefix-map "P" '("publish" . helheim-org-press-map)))

;; <local-leader> P
(setup org
  (:after-load
    (:keymap org-mode-map
      (:bind :state normal
        ", P" '("publish" . helheim-org-press-map)))))

;;; .
(provide 'helheim-org-press)
;;; helheim-org-press.el ends here
