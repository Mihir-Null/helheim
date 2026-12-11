;;; helheim-daily-notes-lib.el -*- lexical-binding: t -*-
;;; Code:

(require 'dash)
(require 'hel)
(require 'org)
(require 'calendar)

;; Defined by the base module `helheim-daily-notes', always loaded first.
(defvar helheim-daily-notes-directory)
(declare-function helheim-daily--file "helheim-daily-notes" (&optional time))

(defconst helheim-daily--name-regexp
  (rx bos (= 4 digit) "-" (= 2 digit) "-" (= 2 digit) ".org" eos)
  "Regexp matching the file name of a daily note, without its directory.")

;;;###autoload
(defun helheim-daily--set-keys ()
  (when (helheim-daily-note-p)
    (hel-keymap-overriding-set :state 'normal
      "] ]" '("next daily note" . helheim-daily-next)
      "[ [" '("previous daily note" . helheim-daily-previous))))

;;;###autoload
(defun helheim-daily-note (arg)
  "Open today's daily note.
With \\[universal-argument], interactively choose a date and open the daily note
for the specified date."
  (interactive "P")
  (let* ((time (if arg (helheim-daily-read-date)))
         (file (helheim-daily--file time))
         (exist (file-exists-p file)))
    (make-directory (file-name-directory file) t)
    (find-file file)
    (unless exist
      (insert (format-time-string "#+title:    %A, %d %b %Y" time) ?\n
              "#+category: daily" ?\n ?\n)
      (save-buffer))))

(defun helheim-daily-read-date ()
  "Read a date with the Org date prompt; days that have a note are marked."
  (let* ((calendar-today-visible-hook '(helheim-daily--mark-in-calendar))
         (calendar-today-invisible-hook '(helheim-daily--mark-in-calendar))
         ;; (org-read-date-prefer-future nil)
         )
    (org-read-date nil t nil "Find daily-note: ")))

(defun helheim-daily--mark-in-calendar ()
  "Highlight in the calendar the visible days that have a daily note."
  (dolist (file (helheim-daily-list-files))
    (-let* (((_ _ _ d m y _ _ _) (-> file
                                     (file-name-nondirectory)
                                     (file-name-sans-extension)
                                     (org-parse-time-string)))
            (date (list m d y)))
      (when (calendar-date-is-visible-p date)
        (calendar-mark-visible-date date 'lazy-highlight)))))

(defun helheim-daily-list-files ()
  "List the daily notes in `helheim-daily-notes-directory', oldest first.
The directory is searched recursively. Only files named after a date,
like 2026-12-31.org, are daily notes: an index.org or a sync-conflict
copy in the directory is not listed."
  (when (file-directory-p helheim-daily-notes-directory)
    (->> (directory-files-recursively helheim-daily-notes-directory
                                      (rx ".org" eos))
         (-filter (lambda (file)
                    (string-match-p helheim-daily--name-regexp
                                    (file-name-nondirectory file))))
         (-sort (lambda (a b)
                  (string< (file-name-nondirectory a)
                           (file-name-nondirectory b)))))))

(defun helheim-daily-note-p (&optional file)
  "Return non-nil if FILE is a daily note, nil otherwise.
A daily note is a file below `helheim-daily-notes-directory' named
after a date, like 2026-12-31.org.
If FILE is not specified, use the current buffer's file-path."
  (when-let* ((file (or file (buffer-file-name (buffer-base-buffer))))
              (file (expand-file-name file)))
    (and (string-match-p helheim-daily--name-regexp
                         (file-name-nondirectory file))
         (file-in-directory-p file helheim-daily-notes-directory))))

;;;###autoload
(defun helheim-daily-next (&optional n)
  "Find the next daily note.
With numeric argument N, move N notes forward; days without a note are
not counted. If N is negative, move to earlier notes."
  (interactive "p")
  (unless (helheim-daily-note-p)
    (user-error "Not in a daily note"))
  (let* ((n (or n 1))
         (dailies (helheim-daily-list-files))
         (file (expand-file-name (buffer-file-name (buffer-base-buffer))))
         (index (-find-index (lambda (elem) (file-equal-p elem file))
                             dailies))
         (target (and index (+ index n))))
    (cond ((null index)
           (user-error "This daily note is not saved yet"))
          ((< target 0)
           (user-error "No previous daily note"))
          ((<= (length dailies) target)
           (user-error "No next daily note"))
          (t (find-file (nth target dailies))))))

;;;###autoload
(defun helheim-daily-previous (&optional n)
  "Find the previous daily note.
With numeric argument N, move N notes back; days without a note are not
counted. If N is negative, move to later notes."
  (interactive "p")
  (helheim-daily-next (- (or n 1))))

;;; .
(provide 'helheim-daily-notes-lib)
;;; helheim-daily-notes-lib.el ends here
