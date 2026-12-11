;;; helheim-org-node.el           -*- lexical-binding: t; no-byte-compile: t -*-
;;; Customization

;; Org may not be loaded yet. Its own default, unless the init file or
;; Customize has set the option.
(defvar org-directory)
(helheim-ensure-option-value 'org-directory "~/org")

(defgroup helheim-org-node nil
  "Helheim's org-node configuration."
  :group 'helheim
  :prefix "helheim-org-node-")

(defcustom helheim-org-node-manage-agenda-files t
  "Whether `org-agenda-files' is generated from the files org-mem knows.
When non-nil, `org-agenda-files' is replaced after every full scan of
org-mem with the files that have something for the agenda: an open TODO
entry, a schedule, a deadline or an active timestamp. Anything else you
put into `org-agenda-files' is lost; list files that must always be
there in `helheim-org-node-extra-agenda-files'.

Set it to nil to manage `org-agenda-files' yourself.

Which files and entries count is decided by the functions in
`helheim-org-mem-agenda-ignored-file-p' and
`helheim-org-mem-agenda-entry-p'."
  :group 'helheim-org-node
  :type 'boolean)

(defcustom helheim-org-node-extra-agenda-files nil
  "Files and directories that are always added to `org-agenda-files'.
Use it for agenda files outside the directories org-mem watches, or for
files that must be in the agenda whatever they contain. It has no
effect when `helheim-org-node-manage-agenda-files' is nil."
  :group 'helheim-org-node
  :type '(repeat (file :tag "File or directory")))

(defcustom helheim-org-node-inactive-todo-states '("MAYBE" "READ")
  "TODO states that do not make a file an agenda file.
An entry in one of these states is not a reason to put its file into
`org-agenda-files'. The done states of `org-todo-keywords' (the ones
after the \"|\") never are, so they need not be listed here."
  :group 'helheim-org-node
  :type '(repeat (string :tag "Keyword")))

(defcustom helheim-org-node-visit-backlink-in-another-window nil
  "When non-nil \"RET\" in backlinks buffer opens target in another window."
  :group 'helheim-org-node
  :type 'boolean
  :set (lambda (symbol value)
         (set-default symbol value)
         (if value
             (advice-add 'org-node-context-visit-thing :around
                         'helheim-open-in-another-window-a)
           (advice-remove 'org-node-context-visit-thing
                          'helheim-open-in-another-window-a))))

;;; Keybindings

(setup org
  ;; Keys available everywhere
  (:global-bind
    "C-c n n"  '("find or create node" . org-node-find)
    "C-c n r"  '("open random node" . org-node-visit-random)
    "C-c n /"  '("search in all nodes" . org-node-grep)
    ;; "C-c n s"  'org-node-seq-dispatch
    "C-c n x"  (cons "maintenance"
                     (define-keymap
                       "t" 'org-mem-list-title-collisions ; "t" for title
                       "a" 'org-node-rename-asset-and-rewrite-links
                       "p" 'org-mem-list-problems
                       "d" 'org-mem-list-dead-id-links
                       "e" 'org-node-list-example
                       "f" 'org-node-list-files
                       "l" 'org-node-lint-all-files
                       "r" 'org-node-list-reflinks
                       "x" '("reset org-mem cache" . org-mem-reset))))
  ;; Keys active in Org-mode
  (with-eval-after-load 'org-keys
    (require 'helheim-org-keys)
    (:keymap org-mode-map
      (:bind
        ;; notes
        "C-c n b"  '("backlinks buffer" . helheim-org-node-backlinks-buffer)
        "C-c n i"  '("add ID" . org-node-nodeify-entry)
        "C-c n I"  '("add ID and ignore" . helheim-org-node-create-ignored-node)
        "C-c n w"  '("refile node" . org-node-refile) ;; "C-c C-w" is `org-refile'
        ;; "C-c n I"  'org-node-insert-include ;; TODO. Not yet a good command.
        ))
    ;; ",i"
    (:keymap helheim-org-insert-map
      (:bind
        "a"  '("add alias" . org-node-add-alias)
        "i"  '("add ID" . org-node-nodeify-entry) ; "ii" - insert ID
        "I"  '("add ID and ignore" . helheim-org-node-create-ignored-node)
        "q"  '("add tags" . org-node-set-tags-here))) ;; or `org-node-add-tags'
    ;; "C-c l" or ",l"
    (:keymap helheim-org-link-map
      (:bind
        "n"  '("insert link to node" . org-node-insert-link)
        "t"  '("node transclusion" . org-node-insert-transclusion)
        "T"  '("node transclusion as subtree" . org-node-insert-transclusion-as-subtree)))))

;;; Config

(defvar org-mem-watch-dirs)

(defun helheim-org-node-ensure-org-directory ()
  "Create `org-directory' when org-mem watches it and it does not exist.
org-mem signals an error for a watched directory that is missing, as the
notes directory is on a first start; the rest of the org-node setup
would then not run.  Other watched directories are left alone."
  (let ((directory (file-name-as-directory (expand-file-name org-directory))))
    (when (and (not (file-remote-p directory))
               (not (file-exists-p directory))
               (seq-some (lambda (dir)
                           (equal (file-name-as-directory (expand-file-name dir))
                                  directory))
                         org-mem-watch-dirs))
      (make-directory directory t))))

(setup org-mem
  (:install t)
  (:defer (:require t))
  (:setopt org-mem-do-sync-with-org-id t
           org-mem-watch-dirs (list org-directory)))

(setup org-node
  (:install t)
  (:defer (:require t))
  (:after-load
    (load "helheim-org-node-lib" nil t)
    (:setopt org-node-prefer-with-heading t
             org-node-creation-fn #'org-node-new-file
             org-node-file-slug-fn #'org-node-slugify-for-web
             org-node-file-timestamp-format (concat helheim-id-format "--") ;; Denote format
             org-node-blank-input-hint nil
             org-node-alter-candidates t
             org-node-affixation-fn 'helheim-org-node-append-tags
             org-node-filter-fn 'helheim-org-node-filter-p)
    ;; We have this information in ID.
    (remove-hook 'org-node-creation-hook #'org-node-ensure-crtime-property)
    (add-hook 'org-mem-post-full-scan-functions #'helheim-org-node-set-agenda-files)
    (helheim-org-node-ensure-org-directory)
    (org-mem-updater-mode)
    (org-node-cache-mode)))

;; (setup org-node-seq
;;   (:after org-node)
;;   (:after-init org-node-seq-mode)
;;   (:require t)
;;   (:setopt org-node-seq-defs
;;            (list
;;             ;; My day-notes, a.k.a. journal/diary.  Currently I still
;;             ;; structure them like org-roam-dailies expects: confined to a
;;             ;; subdirectory, with filenames such as "2024-11-18.org".
;;             ;; This is actually a sequence of files, not sequence of ID-nodes.
;;             (org-node-seq-def-on-filepath-sort-by-basename
;;              "d" "Dailies" helheim-daily-notes-directory))))

;;;; Backlinks drawers

(setup org-node-backlink
  (:setopt org-node-backlink-do-drawers t
           org-node-backlink-drawer-formatter 'helheim-org-node-backlink-format)
  (:after-init org-node-backlink-mode)
  ;; Display backlinks buffer in another window.
  (add-to-list 'display-buffer-alist
               '((major-mode . org-node-context-mode)
                 (display-buffer-reuse-mode-window
                  +display-buffer-based-on-window-count
                  display-buffer-use-some-window)
                 (inhibit-same-window . t)
                 (body-function . select-window)))
  ;; BUG: https://github.com/meedstrom/org-node/issues/180
  ;; TODO: remove when will be fixed
  (advice-add 'org-node-backlink--fix-nearby-drawer :around
              'helheim-org-node-inhibit-auto-fill-a)
  (advice-add 'org-node-backlink--add-to-drawer :around
              'helheim-org-node-inhibit-auto-fill-a))

;;;; Backlinks buffer

(setup org-node-context
  (:after org-node)
  (:setopt org-node-context-collapse-more-than 1) ;; Start in collapsed state.
  (add-hook 'org-node-context-postprocess-hook
            'helheim-org-node-context--add-empty-line-at-eob
            95))

;;; .
(provide 'helheim-org-node)
;;; helheim-org-node.el ends here
