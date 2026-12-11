;;; helheim-daily-notes-test.el --- Tests for helheim-daily-notes -*- lexical-binding: t; -*-
;;; Commentary:
;;
;; Run from the repository root:
;;
;;   bash test/run-ert.sh helheim-daily-notes
;;
;;; Code:

(require 'ert)
(require 'cl-lib)
(require 'hel)

;; The module must load without `org-directory' set by an init file.
(require 'helheim-daily-notes)
(require 'helheim-daily-notes-lib)
(require 'org-capture)
(require 'org-archive) ; Org's development build uses org-archive-tag in org-mode.
(require 'org-clock)   ; Org installs org-check-running-clock on kill-buffer-hook.

(defvar helheim-daily-notes-directory)
(defvar helheim-daily-notes-capture-to-daily)

(defmacro helheim-daily-notes-test--with-notes (names &rest body)
  "Run BODY with a temporary daily directory that has the files NAMES."
  (declare (indent 1))
  `(let* ((helheim-daily-notes-directory
           (file-name-as-directory (make-temp-file "daily-test" t)))
          (find-file-hook nil)
          (org-mode-hook nil)
          (org-inhibit-startup t))
     (unwind-protect
         (progn
           (dolist (name ,names)
             (let ((file (expand-file-name name helheim-daily-notes-directory)))
               (make-directory (file-name-directory file) t)
               (write-region "" nil file nil 'silent)))
           ,@body)
       (dolist (buffer (buffer-list))
         (when-let* ((file (buffer-file-name buffer))
                     ((file-in-directory-p file helheim-daily-notes-directory)))
           (with-current-buffer buffer (set-buffer-modified-p nil))
           (kill-buffer buffer)))
       (delete-directory helheim-daily-notes-directory t))))

(defun helheim-daily-notes-test--names (files)
  (mapcar #'file-name-nondirectory files))

(ert-deftest helheim-daily-notes-test-old-names-still-work ()
  "The misspelled names are aliases of the new ones."
  (should (eq (indirect-variable 'helheimg-daily-directory)
              'helheim-daily-notes-directory))
  (should (eq (indirect-function 'helheimg-daily-note)
              (indirect-function 'helheim-daily-note)))
  (should (eq (keymap-lookup global-map "C-c n d")
              'helheim-daily-note)))

(ert-deftest helheim-daily-notes-test-directory-is-normalized ()
  (let ((helheim-daily-notes-directory helheim-daily-notes-directory))
    (customize-set-variable 'helheim-daily-notes-directory "/tmp/some/daily")
    (should (equal helheim-daily-notes-directory "/tmp/some/daily/"))))

(ert-deftest helheim-daily-notes-test-list-skips-other-files ()
  "Only date-named files are daily notes, in date order."
  (helheim-daily-notes-test--with-notes
      '("2026-01-02.org" "index.org" "2025-12-31.org"
        "2026-01-02.sync-conflict-20260103.org" ".#2026-01-05.org"
        "2026/2026-01-01.org" "notes.txt")
    (should (equal (helheim-daily-notes-test--names (helheim-daily-list-files))
                   '("2025-12-31.org" "2026-01-01.org" "2026-01-02.org")))))

(ert-deftest helheim-daily-notes-test-list-missing-directory ()
  (let ((helheim-daily-notes-directory "/nonexistent/helheim-daily/"))
    (should-not (helheim-daily-list-files))))

(ert-deftest helheim-daily-notes-test-calendar-marks-survive-stray-file ()
  "A file that is not named after a date does not break the date prompt."
  (helheim-daily-notes-test--with-notes '("2026-01-02.org" "index.org")
    (let (marked)
      (cl-letf (((symbol-function 'calendar-date-is-visible-p)
                 (lambda (&rest _) t))
                ((symbol-function 'calendar-mark-visible-date)
                 (lambda (date &rest _) (push date marked))))
        (helheim-daily--mark-in-calendar))
      (should (equal marked '((1 2 2026)))))))

(ert-deftest helheim-daily-notes-test-note-p ()
  (helheim-daily-notes-test--with-notes '("2026-01-02.org" "index.org")
    (should (helheim-daily-note-p
             (expand-file-name "2026-01-02.org" helheim-daily-notes-directory)))
    (should-not (helheim-daily-note-p
                 (expand-file-name "index.org" helheim-daily-notes-directory)))
    (should-not (helheim-daily-note-p "/tmp/elsewhere/2026-01-02.org"))
    (with-temp-buffer
      (should-not (helheim-daily-note-p)))))

(ert-deftest helheim-daily-notes-test-next-and-previous ()
  "Moving by notes stops at both ends instead of wrapping or failing."
  (helheim-daily-notes-test--with-notes
      '("2026-01-01.org" "2026-01-02.org" "2026-01-05.org")
    (cl-flet ((visit (name)
                (find-file (expand-file-name name helheim-daily-notes-directory)))
              (here () (file-name-nondirectory buffer-file-name)))
      (save-window-excursion
        (visit "2026-01-01.org")
        (helheim-daily-next 1)
        (should (equal (here) "2026-01-02.org"))
        (helheim-daily-next 1)
        (should (equal (here) "2026-01-05.org"))
        (should-error (helheim-daily-next 1) :type 'user-error)
        (helheim-daily-previous 2)
        (should (equal (here) "2026-01-01.org"))
        (should-error (helheim-daily-previous 1) :type 'user-error)
        ;; A count that overruns the list is an error, not a wrong note.
        (visit "2026-01-02.org")
        (should-error (helheim-daily-previous 3) :type 'user-error)
        (should-error (helheim-daily-next 5) :type 'user-error)
        (should (equal (here) "2026-01-02.org"))))))

(ert-deftest helheim-daily-notes-test-next-outside-daily-note ()
  (helheim-daily-notes-test--with-notes '("2026-01-01.org" "index.org")
    (save-window-excursion
      (find-file (expand-file-name "index.org" helheim-daily-notes-directory))
      (should-error (helheim-daily-next 1) :type 'user-error))))

(ert-deftest helheim-daily-notes-test-open-creates-directory ()
  "Opening today's note creates the directory and the file header."
  (helheim-daily-notes-test--with-notes nil
    (let ((helheim-daily-notes-directory
           (expand-file-name "sub/daily/" helheim-daily-notes-directory)))
      (save-window-excursion
        (cl-letf (((symbol-function 'message) #'ignore))
          (helheim-daily-note nil))
        (should (equal buffer-file-name (helheim-daily--file)))
        (should (file-exists-p buffer-file-name))
        (goto-char (point-min))
        (should (looking-at-p "#\\+title: "))
        (set-buffer-modified-p nil)
        (kill-buffer)))))

(ert-deftest helheim-daily-notes-test-capture-follows-the-date ()
  "The default capture file is today's note whenever a capture starts."
  (let ((helheim-daily-notes-directory "/tmp/helheim-daily/")
        (org-default-notes-file "/tmp/stale.org")
        (helheim-daily-notes-capture-to-daily t))
    (should (equal (org-capture-expand-file "")
                   (helheim-daily--file)))
    (should (equal (org-capture-expand-file "/tmp/other.org") "/tmp/other.org"))
    (setq helheim-daily-notes-capture-to-daily nil
          org-default-notes-file "/tmp/mine.org")
    (should (equal (org-capture-expand-file "") "/tmp/mine.org"))))

(provide 'helheim-daily-notes-test)
;;; helheim-daily-notes-test.el ends here
