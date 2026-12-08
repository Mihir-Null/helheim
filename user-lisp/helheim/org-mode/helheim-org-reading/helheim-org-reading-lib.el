;;; helheim-org-reading-lib.el                     -*- lexical-binding: t -*-
;;; Commentary:
;;
;; Reading notes live beside the document they annotate and are org-node
;; nodes: every notes file gets a file-level ID. Helheim offers to add
;; directories holding such files to `org-mem-watch-dirs' so org-node
;; indexes them.
;;
;;; Code:

(require 'org)
(require 'org-id)
(require 'seq)
(require 'transient)

(defvar org-mem-watch-dirs)
(defvar org-mem-exclude)
(defvar helheim-org-reading-watch-dirs)
(declare-function org-mem-reset "org-mem")

;;; Watched directories

(defun helheim-org-reading--normalize-dir (dir)
  "Return DIR absolute, with symlinks resolved and a trailing slash."
  (file-name-as-directory (file-truename (expand-file-name dir))))

(defun helheim-org-reading-org-mem-excluded-p (dir)
  "Return non-nil if org-mem never indexes files in DIR.
Like `org-mem--truenames-and-attrs', which drops every file whose
truename contains \"/_\", \"/.\" or an entry of `org-mem-exclude', even
under a directory listed in `org-mem-watch-dirs'."
  (string-match-p (regexp-opt (append '("/_" "/.")
                                      (bound-and-true-p org-mem-exclude)))
                  (helheim-org-reading--normalize-dir dir)))

(defun helheim-org-reading-dir-covered-p (dir dirs)
  "Return non-nil if `org-mem' already indexes DIR when watching DIRS.
That is, if DIR is one of DIRS or inside one of them, and org-mem does
not exclude it (see `helheim-org-reading-org-mem-excluded-p'). Paths
are compared as truenames, so a DIR reached through a symlink, which
org-mem does not follow, is not inside the directory holding the link."
  (let ((dir (helheim-org-reading--normalize-dir dir)))
    (and (not (helheim-org-reading-org-mem-excluded-p dir))
         (seq-some (lambda (watched)
                     (string-prefix-p (helheim-org-reading--normalize-dir watched)
                                      dir))
                   dirs))))

;;;###autoload
(defun helheim-org-reading-merge-watch-dirs (watched extra)
  "Return WATCHED with every directory of EXTRA it does not cover appended."
  (let ((result (copy-sequence watched)))
    (dolist (dir extra result)
      (unless (helheim-org-reading-dir-covered-p dir result)
        (setq result (append result (list dir)))))))

(defvar helheim-org-reading--merged-dirs nil
  "Entries that `helheim-org-reading-sync-watch-dirs' appended last.")

;;;###autoload
(defun helheim-org-reading-sync-watch-dirs ()
  "Make `org-mem-watch-dirs' hold the entries of `helheim-org-reading-watch-dirs'.
Remove the entries this function appended before, then append every
entry that `org-mem-watch-dirs' does not cover. Return non-nil if
`org-mem-watch-dirs' changed."
  (let* ((old org-mem-watch-dirs)
         (base (seq-difference old helheim-org-reading--merged-dirs))
         (new (helheim-org-reading-merge-watch-dirs
               base (default-value 'helheim-org-reading-watch-dirs))))
    (setq helheim-org-reading--merged-dirs (nthcdr (length base) new)
          org-mem-watch-dirs new)
    (not (equal old new))))

(defun helheim-org-reading--org-mem-in-use-p ()
  "Return non-nil if org-mem indexes notes in this Emacs session.
That is, if org-mem or `helheim-org-node', which loads it, is loaded."
  (or (featurep 'org-mem) (featurep 'helheim-org-node)))

(defun helheim-org-reading-register-dir (dir)
  "Offer to make org-node index the notes files in DIR.
Do nothing unless org-mem is in use, or if `org-mem-watch-dirs' or
`helheim-org-reading-watch-dirs' already cover DIR. If org-mem
excludes DIR, say so: watching it would not help. Otherwise ask,
then add DIR to `helheim-org-reading-watch-dirs', save that option with
Customize, and rescan."
  (when (and (helheim-org-reading--org-mem-in-use-p)
             ;; Loading org-mem also merges the saved directories into
             ;; `org-mem-watch-dirs'.
             (require 'org-mem nil t))
    (let ((dir (abbreviate-file-name (file-name-as-directory dir))))
      (cond
       ((helheim-org-reading-org-mem-excluded-p dir)
        (message "Helheim: org-mem does not index %s (see `org-mem-exclude')"
                 dir))
       ((helheim-org-reading-dir-covered-p
         dir (append org-mem-watch-dirs helheim-org-reading-watch-dirs)))
       ((y-or-n-p
         (format "Index notes in %s with org-node (adds it to \
`org-mem-watch-dirs', scanned recursively)? "
                 dir))
        ;; A broken `custom-file' must not abort the org-noter session or
        ;; the highlight this runs in; the option is set either way.
        (with-demoted-errors
            "Helheim: could not save `helheim-org-reading-watch-dirs': %S"
          (customize-save-variable
           'helheim-org-reading-watch-dirs
           (append helheim-org-reading-watch-dirs (list dir))))
        ;; The `:set' function of `helheim-org-reading-watch-dirs' has
        ;; updated `org-mem-watch-dirs' and started a rescan.
        (message "Helheim: added %s to `org-mem-watch-dirs'" dir))))))

;;; Notes files as org-node nodes

(defun helheim-org-reading-file-id ()
  "Return the file-level ID of the current Org buffer, or nil."
  (org-with-wide-buffer
   (goto-char (point-min))
   ;; On a heading line `org-entry-get' would return the heading's ID.
   (and (org-before-first-heading-p)
        (org-entry-get nil "ID"))))

(defun helheim-org-reading-ensure-file-node (title)
  "Turn the current Org buffer into an org-node file node titled TITLE.
Insert a file-level property drawer with a new ID and a #+title line,
unless the buffer already has a file-level ID. Return the ID."
  (or (helheim-org-reading-file-id)
      (let ((id (org-id-new)))
        (org-with-wide-buffer
         (goto-char (point-min))
         (insert ":PROPERTIES:\n"
                 (format ":ID:       %s\n" id)
                 ":END:\n"
                 (format "#+title: %s\n" title)
                 (if (eobp) "" "\n")))
        (when buffer-file-name
          (org-id-add-location id buffer-file-name))
        id)))

(defun helheim-org-reading-create-notes-file (file title &optional body)
  "Create FILE as an org-node file node titled TITLE.
Insert BODY, a string, after the file-level header. If FILE exists,
only make it a node, unless it already has a file-level ID. Then
register FILE's directory with `helheim-org-reading-register-dir'.
Return non-nil if the file was created."
  (let ((new (not (file-exists-p file))))
    (with-current-buffer (find-file-noselect file)
      (unless (helheim-org-reading-file-id)
        (helheim-org-reading-ensure-file-node title)
        (when (and new body)
          (goto-char (point-max))
          (insert "\n" body))
        (save-buffer)
        (helheim-org-reading-register-dir (file-name-directory file))))
    new))

;;; org-noter

(defvar org-noter-get-buffer-file-name-hook)
(defvar org-noter-property-doc-file)
(defvar org-noter-headline-title-decoration)

;;;###autoload
(defun helheim-org-reading-noter-notes-name (document)
  "Return the name of the notes file for DOCUMENT: \"<base>-notes.org\".
Not \"<base>.org\": that is often the Org source DOCUMENT was exported
from. Meant for `org-noter-find-additional-notes-functions', so that
org-noter looks for this name too."
  (concat (file-name-base document) "-notes.org"))

(defun helheim-org-reading-noter-notes-file (document)
  "Return the notes file for DOCUMENT, in the same directory."
  (expand-file-name (helheim-org-reading-noter-notes-name document)
                    (file-name-directory (expand-file-name document))))

;;;###autoload
(defun helheim-org-reading-noter-prepare-notes (&optional _arg document-file-name)
  "Create the notes file beside the document before org-noter looks for it.
Meant for `org-noter-create-session-from-document-hook', ahead of the
default function. The new file already has the document's heading, so
the default function, which this one lets run by returning nil, finds
it as the file that annotates the document and opens it, even when a
\"<base>.org\" exists too.
ARG and DOCUMENT-FILE-NAME are the hook's arguments."
  (when-let* ((document
               (or (run-hook-with-args-until-success
                    'org-noter-get-buffer-file-name-hook major-mode)
                   document-file-name
                   buffer-file-truename)))
    (let ((base (file-name-base document))
          (decoration (or (bound-and-true-p org-noter-headline-title-decoration)
                          "")))
      (helheim-org-reading-create-notes-file
       (helheim-org-reading-noter-notes-file document)
       base
       (format "* %s%s%s\n:PROPERTIES:\n:%s: %s\n:END:\n"
               decoration base decoration
               (or (bound-and-true-p org-noter-property-doc-file)
                   "NOTER_DOCUMENT")
               (file-name-nondirectory document)))))
  nil)

;;; org-pdftools

(declare-function org-pdftools-store-link "org-pdftools")
(defvar pdf-annot-activate-created-annotations)

;;;###autoload
(defun helheim-org-reading-pdftools-store-link ()
  "Store a \"pdf:\" link, but only in a PDF or PDF search results buffer.
`org-store-link' calls every link type's store function in every buffer;
this keeps org-pdftools (and the `epdfinfo' server) from loading anywhere
else.

With a region active, org-pdftools marks the quote with a new annotation
and then reads the PDF window's scroll position from the current buffer.
`pdf-annot-activate-created-annotations' (on in helheim-pdf) would open
and select the annotation's edit buffer in between, and that read fails
there (wrong-type-argument listp t), so it is off while storing."
  (when (derived-mode-p 'pdf-view-mode 'pdf-occur-buffer-mode)
    (let ((pdf-annot-activate-created-annotations nil))
      (org-pdftools-store-link))))

;;; org-remark

;;;###autoload
(defun helheim-org-reading-remark-ensure-node-a (_overlay source-buf notes-buf)
  "Make NOTES-BUF an org-node node before org-remark writes to it.
Before advice for `org-remark-highlight-add'. Only for sources that
visit a file: notes for web pages and the like stay where org-remark puts
them. The notes file is shared by every source in its directory, so
its title names the directory."
  (when-let* (((buffer-file-name source-buf))
              (notes (buffer-file-name notes-buf)))
    (with-current-buffer notes-buf
      (unless (helheim-org-reading-file-id)
        (helheim-org-reading-ensure-file-node
         (format "Margin notes: %s"
                 (file-name-nondirectory
                  (directory-file-name (file-name-directory notes)))))
        (helheim-org-reading-register-dir (file-name-directory notes))))))

;;; Menu

;; The keys repeat those under "C-c r", so the menu also teaches them.
;; "]" and "[" keep the menu open, to step through highlights.
;;;###autoload (autoload 'helheim-org-reading-menu "helheim-org-reading-lib" nil t)
(transient-define-prefix helheim-org-reading-menu ()
  "Menu of reading commands: notes sessions and highlights."
  [["Notes (org-noter)"
    ("n" "notes session" org-noter)
    ("k" "kill notes session" org-noter-kill-session)]
   ["Highlights (org-remark)"
    ("m" "mark" org-remark-mark)
    ("o" "open margin note" org-remark-open)
    ("]" "next" org-remark-view-next :transient t)
    ("[" "previous" org-remark-view-prev :transient t)
    ("d" "delete" org-remark-delete)
    ("t" "show/hide" org-remark-toggle)
    ("r" "remark mode" org-remark-mode)]]
  (interactive)
  ;; Transient refuses to open a menu that names an undefined command.
  (require 'org-noter)
  (require 'org-remark)
  (transient-setup 'helheim-org-reading-menu))

;;; .
(provide 'helheim-org-reading-lib)
;;; helheim-org-reading-lib.el ends here
