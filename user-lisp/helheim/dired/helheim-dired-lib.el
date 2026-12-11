;;; helheim-dired-lib.el                              -*- lexical-binding: t -*-
;;; Code:

(eval-when-compile
  (require 'cl-lib)
  (require 'dash))
(require 'dired)
(require 'hel)

;; Defined in helheim-core.el and helheim-dired.el.
(defvar helheim-file-id-regexp)
(defvar helheim-id-format)
(defvar helheim-dired-listing-switches)
(defvar helheim-dired-portable-listing-switches)
(defvar ls-lisp-use-insert-directory-program)
(defvar image-dired-show-all-from-dir-max-files)
(declare-function helheim-setopt "helheim-setup")
(declare-function image-dired--file-name-regexp "image-dired-util")
(declare-function image-dired-display-thumbs "image-dired")
(declare-function dired-subtree--get-ov "dired-subtree")
(declare-function dired-rename-file "dired-aux")

;;; Listing switches

(defun helheim-dired--gnu-ls-p (program)
  "Return non-nil if PROGRAM is an `ls' that takes GNU long options."
  (and program
       (ignore-errors
         (eql 0 (call-process program nil nil nil
                              "--group-directories-first" "-d" "/")))))

(defun helheim-dired-setup-listing ()
  "Give `dired-listing-switches' a default that works on this machine.
With a GNU `ls' use `helheim-dired-listing-switches'.  If `ls' is not
GNU (macOS, BSD) but GNU coreutils provide `gls', use that program.
Otherwise let Emacs list directories itself (`ls-lisp') with
`helheim-dired-portable-listing-switches'.

Values that you set with `setopt' for `dired-listing-switches',
`insert-directory-program' or `ls-lisp-use-insert-directory-program'
are kept.  Return the symbol `gnu', `gls' or `ls-lisp' for the case
chosen."
  (let ((gls (executable-find "gls")))
    (cond ((helheim-dired--gnu-ls-p insert-directory-program)
           (helheim-setopt 'dired-listing-switches
                           helheim-dired-listing-switches)
           'gnu)
          ((helheim-dired--gnu-ls-p gls)
           (helheim-setopt 'insert-directory-program gls)
           (helheim-setopt 'dired-listing-switches
                           helheim-dired-listing-switches)
           'gls)
          (t
           (require 'ls-lisp)
           (helheim-setopt 'ls-lisp-use-insert-directory-program nil)
           (helheim-setopt 'dired-listing-switches
                           helheim-dired-portable-listing-switches)
           'ls-lisp))))

;;; Commands

;; j
(defun helheim-dired-next-line (count)
  (interactive "p" dired-mode)
  (if (region-active-p)
      (hel-expand-line-selection count)
    (dired-next-line count)))

;; k
(defun helheim-dired-previous-line (count)
  (interactive "p" dired-mode)
  (if (region-active-p)
      (hel-expand-line-selection (- count))
    (dired-previous-line count)))

;; v
(defun helheim-dired-toggle-selection ()
  "Toggle selection."
  (interactive nil dired-mode)
  (if (use-region-p)
      (deactivate-mark)
    (hel-expand-line-selection 1)))

;; To make it easier to find it in M-x menu.
(defalias '+dired-copy-file-name #'dired-copy-filename-as-kill)

(defun +dired-copy-file-path ()
  "Copy full file name (including path) into kill ring."
  (interactive nil dired-mode)
  (dired-copy-filename-as-kill 0))

(defun +dired-do-flagged-delete-permanently ()
  "Delete files permanently instead of trashing them."
  (declare (interactive-only t))
  (interactive nil dired-mode)
  (let ((delete-by-moving-to-trash nil))
    (dired-do-flagged-delete)))

(defalias '+dired-delete-permanently #'+dired-do-flagged-delete-permanently)

;;; dired-subtree

;; Make `dired-subtree-beginning' and `dired-subtree-end' commands
;; work also on the top level and not only in actual subtrees. This
;; also fix `dired-subtree-mark-subtree'.
(define-advice dired-subtree-beginning (:override () helheim)
  "Go to the first file in this subtree."
  (interactive)
  (if-let* ((ov (dired-subtree--get-ov)))
      (progn
        (goto-char (overlay-start ov))
        (dired-move-to-filename))
    ;; else
    (call-interactively #'dired-prev-subdir)
    (while (and (< (point) (point-max))
                (dired-between-files))
      (forward-line 1))))

(define-advice dired-subtree-end (:override () helheim)
  "Go to the last file in this subtree."
  (interactive)
  (if-let* ((ov (dired-subtree--get-ov)))
      (progn
        (goto-char (overlay-end ov))
        (dired-previous-line 1))
    (call-interactively #'dired-next-subdir)))

;;; image-dired

;; TODO: Upstream this.
;; FIX: Original `image-dired-show-all-from-dir' command is inaccurate written:
;;   it calls `image-dired-display-thumbs' which creates and displays
;;   `image-dired-thumbnail-buffer' with `pop-to-buffer' and calls
;;   `image-dired--update-header-line'. And then it does it again itself.
(define-advice image-dired-show-all-from-dir (:override (dir) helheim)
  "Make a thumbnail buffer for all images in DIR and display it.
Any file matching `image-dired--file-name-regexp' is considered an
image file."
  (interactive "DShow thumbnails for directory: ")
  (dired dir)
  (dired-mark-files-regexp (image-dired--file-name-regexp))
  (let ((files (dired-get-marked-files nil nil nil t)))
    (cond ((null (cdr files))
           (message "No image files in directory"))
          ((or (not image-dired-show-all-from-dir-max-files)
               (<= (length (cdr files)) image-dired-show-all-from-dir-max-files)
               (and (length> (cdr files) image-dired-show-all-from-dir-max-files)
                    (y-or-n-p
                     (format
                      "Directory contains more than %d image files.  Proceed?"
                      image-dired-show-all-from-dir-max-files))))
           (image-dired-display-thumbs)
           (let ((inhibit-message t))
             (dired-unmark-all-marks))
           (setq default-directory dir))
          (t
           (message "Image-Dired canceled")))))

;;; Prepend file name with ID

;;;###autoload
(defun helheim-dired-do-add-id ()
  "Prepend marked files names with timestamp based ID.
If file already has ID — do nothing.  A file that cannot be renamed is
reported and the remaining files are still processed."
  (declare (interactive-only t))
  (interactive nil dired-mode)
  (let (failed)
    (dolist (file (dired-get-marked-files))
      (unless (helheim-dired-file-id file)
        (condition-case err
            (helheim-file-add-id file)
          (error
           (push (format "%s: %s" (file-name-nondirectory file)
                         (error-message-string err))
                 failed)))))
    (dired-revert)
    (when failed
      (message "Could not add an ID to %s"
               (string-join (nreverse failed) "; ")))))

;;;###autoload
(defun helheim-dired-file-id (file)
  "Return FILE's ID if it has one."
  (let ((filename (file-name-nondirectory file)))
    (if (string-match helheim-file-id-regexp filename)
        (match-string-no-properties 1 filename))))

(defun helheim-file-add-id (file)
  "Prepend FILE name with timebased ID and return the new name.
FILE should be absolute filepath.  The ID is based on FILE creation
time, or on its modification time when that is earlier or the creation
time is not known.  If ID is taken, bump it one second until free one.

The file is renamed with `dired-rename-file', so buffers that visit it
follow the new name and `dired-vc-rename-file' is honored."
  (let* ((dir (file-name-directory file))
         (filename (file-name-nondirectory file))
         (time (let ((created (helheim-dired--file-creation-time file))
                     (modified (helheim-dired--file-modification-time file)))
                 (if (and created (time-less-p created modified))
                     created
                   modified)))
         newname)
    (while (file-exists-p
            (setq newname (-> (format "%s--%s"
                                      (format-time-string helheim-id-format time)
                                      filename)
                              (expand-file-name dir))))
      (cl-callf time-add time 1))
    (dired-rename-file file newname nil)
    newname))

(defun helheim-dired--file-creation-time (file)
  "Return the creation time of FILE, or nil if it is not known.
It is read with `stat' from GNU coreutils.  The result is nil for a
remote file, without that program, and on a file system that does not
record the creation time."
  (unless (file-remote-p file)
    (ignore-errors
      (let ((seconds (string-to-number
                      (car (process-lines "stat" "--format=%W"
                                          (expand-file-name file))))))
        ;; `stat' prints 0 (older versions: -1 or "-") for "unknown".
        (and (> seconds 0)
             (time-convert seconds 'list))))))

(defun helheim-dired--file-modification-time (filepath)
  (file-attribute-modification-time (file-attributes filepath)))

;;; .
(provide 'helheim-dired-lib)
;;; helheim-dired-lib.el ends here
