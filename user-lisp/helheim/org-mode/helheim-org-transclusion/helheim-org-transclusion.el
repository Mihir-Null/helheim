;;; helheim-org-transclusion.el   -*- lexical-binding: t; no-byte-compile: t -*-
;;; Commentary:
;;
;; Transclusion of Org content through native Org links and IDs with
;; https://github.com/nobiot/org-transclusion
;;
;; A transclusion is an ordinary keyword line:
;;
;;   #+transclude: [[id:20250322T131856][Some node]] :level auto
;;
;; `org-transclusion-mode' renders the linked content read-only below it.
;; On save the rendered text is removed, so files on disk keep only the
;; keyword line.
;;
;;; Keybindings

(defvar-keymap helheim-org-transclusion-map
  :prefix 'helheim-org-transclusion-map
  "t"  '("toggle transclusion mode" . org-transclusion-mode)
  "i"  '("insert #+transclude" . org-transclusion-insert)
  "m"  '("make from link at point" . org-transclusion-make-from-link)
  "n"  '("transclude node" . org-node-insert-transclusion)
  "N"  '("transclude node as subtree" . org-node-insert-transclusion-as-subtree)
  "a"  '("add at point" . org-transclusion-add)
  "A"  '("add all" . org-transclusion-add-all)
  "r"  '("remove at point" . org-transclusion-remove)
  "R"  '("remove all" . org-transclusion-remove-all)
  "g"  '("refresh" . org-transclusion-refresh)
  "d"  '("detach (make a copy)" . org-transclusion-detach)
  "o"  '("open source" . org-transclusion-open-source)
  "O"  '("move to source" . org-transclusion-move-to-source)
  "e"  '("live-sync edit" . org-transclusion-live-sync-start))

(setup org
  (with-eval-after-load 'org-keys
    (require 'helheim-org-keys)
    ;; ",l" / "C-c l" — the links prefix of helheim-org.
    (:keymap helheim-org-link-map
      (:bind
        "e"  '("embed (transclusion)" . helheim-org-transclusion-map)))
    ;; <leader>
    (:keymap org-mode-map
      (:bind
        "C-c t T"  '("transclusion mode" . org-transclusion-mode)))))

;; Embark action on any Org link: replace it with a "#+transclude:" line.
(setup embark-org
  (:after-load
    (:keymap embark-org-link-map
      (:bind
        "T"  '("transclude link" . org-transclusion-make-from-link)))))

;;; Config

(setup org-transclusion
  (:install t)
  ;; Commands that are meaningful only once the package is loaded, but
  ;; which are bound above, so they must be callable before that.
  (:command org-transclusion-insert
            org-transclusion-remove
            org-transclusion-remove-all
            org-transclusion-refresh
            org-transclusion-detach
            org-transclusion-open-source
            org-transclusion-move-to-source
            org-transclusion-live-sync-start)
  ;; Do not copy the property drawer and keywords (#+property:, #+title:...)
  ;; of the source. Otherwise the same ID appears twice in the buffer, and
  ;; org-node / org-id would find the copy instead of the original node.
  ;; Org-node refuses to work in buffers with unsafe transclusions.
  (:setopt org-transclusion-exclude-elements '(property-drawer keyword))
  ;; Helheim turns on org-indent in Org buffers.  The indent-mode extension
  ;; keeps transcluded text aligned with it, and defines the variable
  ;; `org-transclusion-indent-mode', which org-transclusion 1.4.0 reads
  ;; unconditionally whenever text under a source overlay changes.
  ;; Add it only after load: org-transclusion.el loads its extensions
  ;; before it provides itself, and this one requires org-transclusion,
  ;; so loading it then fails with "Recursive load".  Setting the option
  ;; once the feature is provided loads the extensions again.
  (:after-load
    (unless (memq 'org-transclusion-indent-mode org-transclusion-extensions)
      (setopt org-transclusion-extensions
              (append org-transclusion-extensions
                      '(org-transclusion-indent-mode)))))
  ;; Saving while live-sync is on would write the rendered text over the
  ;; "#+transclude:" line, so exit live-sync first.
  (:after-load (load "helheim-org-transclusion-lib" nil t))
  (:hook org-transclusion-mode-hook helheim-org-transclusion-save-guard-h)
  ;; Open source in another window, keeping the transcluding buffer visible.
  (:setopt org-transclusion-open-source-display-action-list
           '(nil (inhibit-same-window . t)))
  (:blackout org-transclusion-mode))

;;; .
(provide 'helheim-org-transclusion)
;;; helheim-org-transclusion.el ends here
