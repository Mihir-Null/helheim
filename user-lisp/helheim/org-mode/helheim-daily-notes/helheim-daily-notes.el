;;; helheim-daily-notes.el -*- lexical-binding: t; no-byte-compile: t -*-
;;; Code:

(require 'dash)
(require 'helheim-lib) ; `helheim-ensure-option-value'

;; Org may not be loaded yet. Its own default, unless the init file or
;; Customize has set the option.
(defvar org-directory)
(helheim-ensure-option-value 'org-directory "~/org")
(defvar org-default-notes-file)

;;; Customization

(defgroup helheim-daily-notes nil
  "Daily notes: one Org file per day."
  :group 'helheim
  :prefix "helheim-daily-")

(define-obsolete-variable-alias 'helheimg-daily-directory
  'helheim-daily-notes-directory "2026-12")

(defcustom helheim-daily-notes-capture-to-daily t
  "Whether `org-capture' files notes into today's daily note by default.
When non-nil, `org-default-notes-file' is set to today's daily note
each time Org looks up the target of a capture, so capture templates
that name no target file land there, also in a session that runs past
midnight.

Set it to nil to keep your own `org-default-notes-file'."
  :group 'helheim-daily-notes
  :type 'boolean)

(defcustom helheim-daily-notes-directory (expand-file-name "daily/" org-directory)
  "Directory of the daily notes.
A daily note is a file in it named after its date: 2026-12-31.org.
Other Org files in the directory are left alone."
  :group 'helheim-daily-notes
  :type 'directory
  :set (lambda (symbol value)
         (set-default symbol (-> (expand-file-name value)
                                 (file-name-as-directory)))))

;;; Today's note

;; These two are here, not in the lib file, so that keeping
;; `org-default-notes-file' current does not load Org at startup.

(defun helheim-daily--file (&optional time)
  "Return the file name of the daily note for TIME, today by default."
  (expand-file-name (format-time-string "%Y-%m-%d.org" time)
                    helheim-daily-notes-directory))

(defun helheim-daily--refresh-default-notes-file (&rest _)
  "Point `org-default-notes-file' at today's daily note.
Does nothing when `helheim-daily-notes-capture-to-daily' is nil."
  (when helheim-daily-notes-capture-to-daily
    (setq org-default-notes-file (helheim-daily--file))))

;; `org-capture-expand-file' is where Org reads the variable.
(advice-add 'org-capture-expand-file :before
            #'helheim-daily--refresh-default-notes-file)

;;; Keybindings

(define-obsolete-function-alias 'helheimg-daily-note
  #'helheim-daily-note "2026-12")

;; <leader>
(keymap-global-set "C-c n d" '("daily note" . helheim-daily-note))

(add-hook 'org-mode-hook 'helheim-daily--set-keys)

;;; .
(provide 'helheim-daily-notes)
;;; helheim-daily-notes.el ends here
