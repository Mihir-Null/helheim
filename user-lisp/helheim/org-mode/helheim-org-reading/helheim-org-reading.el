;;; helheim-org-reading.el        -*- lexical-binding: t; no-byte-compile: t -*-
;;; Commentary:
;;
;; Academic reading and annotation on top of `helheim-pdf':
;;
;;   org-noter         — notes buffer synchronized with the document.
;;   org-pdftools      — "pdf:" Org links to a page, an annotation or a search.
;;   org-remark        — highlights and margin notes for text sources
;;                       (Org, Markdown, Info, EWW, EPUB...).
;;
;; Notes are org-node nodes that live beside the document they annotate:
;; "paper.pdf" gets "paper-notes.org" (org-noter; not "paper.org", which
;; is often the source "paper.pdf" was exported from); text files share one
;; "marginalia.org" per directory (org-remark's default, which also lets
;; `org-remark-global-tracking-mode' load and show the notes again when the
;; source is reopened). Each gets a file-level ID when created, and
;; Helheim offers to add its directory to `org-mem-watch-dirs' (through
;; `helheim-org-reading-watch-dirs') so org-node finds it.
;;
;;; Code:

(require 'helheim-pdf)

;;; Customization

(defcustom helheim-org-reading-watch-dirs nil
  "Directories with reading notes that `org-mem' should also scan.
When it creates the first notes file in a directory that
`org-mem-watch-dirs' does not cover, Helheim offers to add the
directory here and saves this option with Customize. Every entry is
appended to `org-mem-watch-dirs'. Remove an entry to stop indexing it.
If you set `org-mem-watch-dirs' yourself after org-mem has loaded, the
entries are appended again the next time this option is set, or after
a restart."
  :group 'helheim
  :type '(repeat directory)
  :set (lambda (symbol value)
         (set-default symbol value)
         (if (featurep 'org-mem)
             (when (and (helheim-org-reading-sync-watch-dirs)
                        (fboundp 'org-mem-reset))
               (org-mem-reset))
           (with-eval-after-load 'org-mem
             (helheim-org-reading-sync-watch-dirs)))))

;;; Keybindings

(which-key-add-key-based-replacements "C-c r" "reading")

(setup org-noter
  (:global-bind
    "C-c r n"  '("notes session" . org-noter)
    "C-c r k"  '("kill notes session" . org-noter-kill-session)
    "C-c r ?"  '("menu" . helheim-org-reading-menu)))

(setup org-remark
  (:global-bind
    "C-c r m"  '("mark (highlight)" . org-remark-mark)
    "C-c r o"  '("open margin note" . org-remark-open)
    "C-c r ]"  '("next highlight" . org-remark-view-next)
    "C-c r ["  '("previous highlight" . org-remark-view-prev)
    "C-c r d"  '("delete highlight" . org-remark-delete)
    "C-c r t"  '("toggle highlights" . org-remark-toggle)
    "C-c r r"  '("remark mode" . org-remark-mode)))

;;; org-noter

(setup org-noter
  (:install t)
  (:setopt
    ;; Notes live beside the document; see Commentary.
    org-noter-notes-search-path nil
    org-noter-default-notes-file-names nil
    ;; Helheim works with tabs, not frames: open the session in the
    ;; selected frame, document and notes side by side.
    org-noter-always-create-frame nil
    org-noter-kill-frame-at-session-end nil
    ;; Reopen the document where you left off.
    org-noter-auto-save-last-location t)
  (:after-load
    (add-hook 'org-noter-find-additional-notes-functions
              #'helheim-org-reading-noter-notes-name)
    (add-hook 'org-noter-create-session-from-document-hook
              #'helheim-org-reading-noter-prepare-notes)))

(setup org-noter-core
  (:command org-noter-kill-session))

;;; PDF links

(setup org-pdftools
  (:install t)
  ;; `org-pdftools-setup-link' would load org-pdftools, which loads
  ;; pdf-annot, which starts the `epdfinfo' server: too much to do every time
  ;; Org loads. So register the "pdf:" link type with org-pdftools' autoloaded
  ;; handlers here, and let org-pdftools load on first use. Do not call
  ;; `org-pdftools-setup-link' after load either: it would replace the
  ;; :store function, which keeps `org-store-link' from loading org-pdftools
  ;; in every other buffer.
  (with-eval-after-load 'org
    (org-link-set-parameters (or (bound-and-true-p org-pdftools-link-prefix)
                                 "pdf")
                             :follow #'org-pdftools-open
                             :complete #'org-pdftools-complete-link
                             :store #'helheim-org-reading-pdftools-store-link
                             :export #'org-pdftools-export)))

;;; org-remark

(setup org-remark
  (:install t)
  (:command org-remark-open
            org-remark-view-next
            org-remark-view-prev
            org-remark-delete
            org-remark-toggle)
  ;; Turn `org-remark-mode' on when a file that has margin notes is opened,
  ;; so its highlights show up.
  (:after-init org-remark-global-tracking-mode)
  (:after-load
    (advice-add 'org-remark-highlight-add :before
                #'helheim-org-reading-remark-ensure-node-a)))

;;; .
(provide 'helheim-org-reading)
;;; helheim-org-reading.el ends here
