;;; helheim-org-node-lib.el                           -*- lexical-binding: t -*-

(require 'dash)
(require 'org)
(require 'org-mem)

(defun helheim-org-node-append-tags (node title)
  "Append NODE\\='s tags to TITLE."
  (list title
        ""
        (if-let* ((tags (org-mem-entry-tags node)))
            (propertize (concat "   :" (string-join tags ":") ":")
                        'face 'org-node-tag)
          "")))

(defun helheim-org-node-filter-p (node)
  "Hide NODE if it has or inherits an :IGNORE: or :ROAM_EXCLUDE: properties."
  (not (or (org-mem-property-with-inheritance "IGNORE" node)
           (org-mem-property-with-inheritance "ROAM_EXCLUDE" node))))

;;; Backlinks drawers

(defun helheim-org-node-backlink-format (id desc &optional _time)
  "Format as list item: \"- [[id:ID][Node title]]\".
ID and DESC are link id and description, TIME a Lisp time value."
  (concat "- " (org-link-make-string (concat "id:" id)
                                     (org-link-display-format desc))))

(defun helheim-org-node-inhibit-auto-fill-a (orig-fun &rest args)
  "Fix for https://github.com/meedstrom/org-node/issues/180"
  (let ((auto-fill-function nil))
    (apply orig-fun args)))

;;; Backlinks buffer

(defun helheim-org-node-context--add-empty-line-at-eob ()
  "Add empty line at the end of a section to separate it from the following one."
  (goto-char (point-max))
  (insert "\n"))

(defvar org-node-context-main-buffer)
(declare-function org-node-context--refresh "org-node-context")

(defun helheim-org-node-backlinks-buffer ()
  "Show backlinks buffer for the node at point.
The node is the nearest entry at or above point that has an ID.
Org-node native command is `org-node-context-dwim'."
  (interactive)
  (unless (derived-mode-p 'org-mode)
    (user-error "Not in an Org buffer"))
  (let ((id (or (org-entry-get-with-inheritance "ID")
                (user-error "No node at point: give the entry an ID first"))))
    (require 'org-node-context)
    (let ((buffer (get-buffer-create org-node-context-main-buffer)))
      (org-node-context--refresh buffer id)
      (progn (set-buffer buffer)
             (goto-char (point-min)))
      (display-buffer buffer))))

(defun helheim-open-in-another-window-a (orig-fun &rest args)
  "Open backlinks buffer in another window."
  ;; Set `display-buffer-overriding-action' only if it wasn't set before
  ;; us by `same-window-prefix' or `other-window-prefix' or any other.
  (if (equal display-buffer-overriding-action '(nil . nil))
      (let ((display-buffer-overriding-action
             '(nil
               (inhibit-same-window . t))))
        (apply orig-fun args))
    ;; else
    (apply orig-fun args)))

;;; Auto generate agenda files list

;; Options of the base module `helheim-org-node', always loaded first.
(defvar helheim-org-node-manage-agenda-files)
(defvar helheim-org-node-extra-agenda-files)
(defvar helheim-org-node-inactive-todo-states)
(defvar org-agenda-files)

(defcustom helheim-org-mem-agenda-ignored-file-p
  'helheim-org-mem-agenda-ignored-file-default-p
  "The predicate that should return non-nil if FILE should not be included
into `org-agenda-files'."
  :type 'function
  :group 'helheim-org-node)

(defcustom helheim-org-mem-agenda-entry-p
  'helheim-org-mem-agenda-entry-default-p
  "The predicate that should return non-nil if file containing ENTRY should
be included into `org-agenda-files'."
  :type 'function
  :group 'helheim-org-node)

(defun helheim-org-node--watched-name (file)
  "Return FILE relative to the directory in `org-mem-watch-dirs' it is in.
Return the file name without its directory when FILE is in none."
  (let ((file (expand-file-name file)))
    (or (--some (let ((dir (file-name-as-directory (file-truename it))))
                  (and (string-prefix-p dir file)
                       (substring file (length dir))))
                org-mem-watch-dirs)
        (file-name-nondirectory file))))

(defun helheim-org-mem-agenda-ignored-file-default-p (file)
  "Return non-nil if FILE should not be included into `org-agenda-files'.
Exclude files with:

- the word \"archive\" in their name or in the name of a directory below
  the watched directory (`org-mem-watch-dirs'), like \"notes.org_archive\"
  or \"archive/2025.org\". The path up to the watched directory does not
  count: notes in \"/home/archivist/notes/\" are not excluded.

- #+category: ignore"
  (or (string-search "archive" (helheim-org-node--watched-name file))
      (-> (alist-get "CATEGORY" (org-mem-file-keywords file) nil nil #'string=)
          (-first-item)
          (equal "ignore"))))

(defun helheim-org-node-done-keywords ()
  "Return the done states of the default value of `org-todo-keywords'.
They are the keywords after the \"|\" of each sequence, or the last
keyword of a sequence that has no \"|\"."
  (-uniq
   (-mapcat (lambda (sequence)
              (let ((keywords (--map (replace-regexp-in-string "(.*)\\'" "" it)
                                     (cdr sequence))))
                (if (member "|" keywords)
                    (cdr (member "|" keywords))
                  (last keywords))))
            (default-value 'org-todo-keywords))))

(defun helheim-org-node-open-todo-state-p (state)
  "Return non-nil if the TODO STATE marks work that is still to do.
STATE is a string or nil. Done states and the states in
`helheim-org-node-inactive-todo-states' do not count."
  (and state
       (not (member state helheim-org-node-inactive-todo-states))
       (not (member state (helheim-org-node-done-keywords)))))

(defun helheim-org-mem-agenda-entry-default-p (entry)
  "Return non-nil if file containing ENTRY should be included into
`org-agenda-files'.
ENTRY counts when it has an active timestamp, or when it is not closed
and has a schedule, a deadline or an open TODO state (see
`helheim-org-node-open-todo-state-p')."
  (or (org-mem-entry-active-timestamps entry)
      (and (not (org-mem-entry-closed entry))
           (or (helheim-org-node-open-todo-state-p
                (org-mem-entry-todo-state entry))
               (org-mem-entry-scheduled entry)
               (org-mem-entry-deadline entry)))))

(defun helheim-org-node-agenda-files ()
  "Return the list of agenda files computed from org-mem's data.
It is followed by `helheim-org-node-extra-agenda-files'."
  (-union (-filter (lambda (file)
                     (and (not (funcall helheim-org-mem-agenda-ignored-file-p file))
                          (-find helheim-org-mem-agenda-entry-p
                                 (org-mem-entries-in file))))
                   (org-mem-all-files))
          helheim-org-node-extra-agenda-files))

(defun helheim-org-node-set-agenda-files (&rest _)
  "Auto generate `org-agenda-files' list.
Does nothing when `helheim-org-node-manage-agenda-files' is nil."
  (when helheim-org-node-manage-agenda-files
    (setq org-agenda-files (helheim-org-node-agenda-files))))

(define-obsolete-function-alias 'helheim-set-agenda-files
  #'helheim-org-node-set-agenda-files "2026-12")

;;; Commands

(defun helheim-org-node-create-ignored-node ()
  "Add ID to node, and say Org-node to ignore it."
  (interactive)
  (call-interactively 'org-node-nodeify-entry)
  (org-set-property "ROAM_EXCLUDE" "t"))

(define-obsolete-function-alias 'helheimg-org-node-create-ignored-node
  #'helheim-org-node-create-ignored-node "2026-12")

;;; .
(provide 'helheim-org-node-lib)
;;; helheim-org-node-lib.el ends here
