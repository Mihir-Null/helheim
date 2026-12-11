;;; helheim-essentials-test.el --- Tests for the everyday Helheim modules -*- lexical-binding: t; -*-

;;; Commentary:
;;
;; Covers edit-indirect, wrap-line, ibuffer, dired, tab-bar, modeline, search
;; and embark.  The modules are loaded without a package manager, so nothing
;; is installed.

;;; Code:

(require 'ert)
(require 'wid-edit)
(require 'cl-lib)
(require 'hel)
(require 'helheim-setup)

(defvar helheim-package-manager)
(defvar helheim-edit-indirect-dedent)
(defvar helheim-ibuffer-extra-filter-groups)
(defvar helheim-ibuffer-name-column-width)
(defvar consult-fd-args)
(defvar server-after-make-frame-hook)
(declare-function hel-paredit-mode "hel-paredit")
(declare-function hel-normal-state "hel-core")
(defvar transient-common-command-prefix)
(defvar transient--prefix)
(declare-function transient-setup "transient")
(declare-function transient-get-suffix "transient")
(declare-function transient--emergency-exit "transient")

;;; edit-indirect

(load "helheim-edit-indirect-lib" nil t)

(defmacro helheim-essentials-test--with-edit (text beg-line end-line &rest body)
  "Insert TEXT, edit lines BEG-LINE..END-LINE indirectly and run BODY there.
BODY runs in the edit buffer with `parent' bound to the parent buffer."
  (declare (indent 3))
  `(save-window-excursion
     (with-temp-buffer
       (insert ,text)
       (let ((parent (current-buffer))
             (transient-mark-mode t))
         (ignore parent)
         (goto-char (point-min))
         (forward-line (1- ,beg-line))
         (set-mark (point))
         (forward-line (1+ (- ,end-line ,beg-line)))
         (activate-mark)
         (helheim-edit-region-indirect)
         (let ((edit (current-buffer)))
           (should-not (eq edit parent))
           (unwind-protect
               (progn ,@body)
             (when (buffer-live-p edit)
               (with-current-buffer edit (edit-indirect-abort)))))))))

(ert-deftest helheim-essentials-common-indentation ()
  (with-temp-buffer
    (insert "    a\n\n      b\n  \n    c\n")
    (should (= (helheim-common-indentation) 4)))
  (with-temp-buffer
    (insert "\n  \n")
    (should (= (helheim-common-indentation) 0)))
  (with-temp-buffer
    (insert "a\n    b\n")
    (should (= (helheim-common-indentation) 0))))

(ert-deftest helheim-essentials-edit-indirect-dedent-round-trip ()
  (let ((helheim-edit-indirect-dedent t)
        (indent-tabs-mode nil))
    (helheim-essentials-test--with-edit "top\n    one\n      two\n    three\nend\n" 2 4
      (should (equal (buffer-string) "one\n  two\nthree\n"))
      (should-not (buffer-modified-p))
      (goto-char (point-max))
      (insert "four\n")
      (edit-indirect-commit)
      (should (equal (with-current-buffer parent (buffer-string))
                     "top\n    one\n      two\n    three\n    four\nend\n")))))

(ert-deftest helheim-essentials-edit-indirect-save-keeps-edit-buffer-dedented ()
  (let ((helheim-edit-indirect-dedent t)
        (indent-tabs-mode nil))
    (helheim-essentials-test--with-edit "    one\n    two\n" 1 2
      (goto-char (point-min))
      (insert "zero\n")
      (edit-indirect-save)
      (should (equal (buffer-string) "zero\none\ntwo\n"))
      (should (equal (with-current-buffer parent (buffer-string))
                     "    zero\n    one\n    two\n"))
      ;; A second save must not indent twice.
      (goto-char (point-max))
      (insert "three\n")
      (edit-indirect-save)
      (should (equal (with-current-buffer parent (buffer-string))
                     "    zero\n    one\n    two\n    three\n")))))

(ert-deftest helheim-essentials-edit-indirect-dedent-can-be-disabled ()
  (let ((helheim-edit-indirect-dedent nil))
    (helheim-essentials-test--with-edit "    one\n    two\n" 1 2
      (should (equal (buffer-string) "    one\n    two\n")))))

(ert-deftest helheim-essentials-edit-indirect-prefix-reads-a-mode ()
  (let (seen)
    (cl-letf (((symbol-function 'completing-read)
               (lambda (_prompt collection _pred require-match &rest _)
                 (setq seen (list (and (member "text-mode" collection) t)
                                  require-match))
                 "text-mode")))
      (save-window-excursion
        (with-temp-buffer
          (emacs-lisp-mode)
          (insert "(a)\n(b)\n")
          (let ((transient-mark-mode t)
                (parent (current-buffer)))
            (goto-char (point-min))
            (set-mark (point))
            (goto-char (point-max))
            (activate-mark)
            (helheim-edit-region-indirect '(4))
            (let ((edit (current-buffer)))
              (should-not (eq edit parent))
              (unwind-protect
                  (progn
                    (should (eq major-mode 'text-mode))
                    (should (equal seen '(t t)))
                    (should (equal (buffer-string) "(a)\n(b)\n")))
                (when (buffer-live-p edit)
                  (with-current-buffer edit (edit-indirect-abort)))))))))))

;;; wrap-line

(require 'adaptive-wrap)
(require 'visual-fill-column)
(require 'wrap-line)

(defun helheim-essentials-test--wrap-state ()
  (list (and auto-fill-function t)
        (and visual-line-mode t)
        (and visual-fill-column-mode t)
        (and adaptive-wrap-prefix-mode t)))

(ert-deftest helheim-essentials-wrap-line-restores-previous-state ()
  (with-temp-buffer
    (prog-mode)
    (should (equal (helheim-essentials-test--wrap-state) '(nil nil nil nil)))
    (+wrap-line-mode 1)
    (should (equal (helheim-essentials-test--wrap-state) '(nil t t t)))
    (+wrap-line-mode -1)
    (should (equal (helheim-essentials-test--wrap-state) '(nil nil nil nil))))
  ;; Auto-fill and visual-line that were on before come back.
  (with-temp-buffer
    (prog-mode)
    (auto-fill-mode 1)
    (visual-line-mode 1)
    (+wrap-line-mode 1)
    (+wrap-line-mode 1)
    (should (equal (helheim-essentials-test--wrap-state) '(nil t t t)))
    (+wrap-line-mode -1)
    (should (equal (helheim-essentials-test--wrap-state) '(t t nil nil)))))

(ert-deftest helheim-essentials-wrap-line-off-after-mode-change ()
  "Disabling with no saved state must not turn auto-fill on."
  (with-temp-buffer
    (prog-mode)
    (+wrap-line-mode 1)
    (text-mode)
    (+wrap-line-mode -1)
    (should (equal (helheim-essentials-test--wrap-state) '(nil nil nil nil)))))

(ert-deftest helheim-essentials-wrap-line-visual-modes-skip-adaptive-wrap ()
  (let ((+wrap-line-visual-modes '(text-mode)))
    (with-temp-buffer
      (text-mode)
      (adaptive-wrap-prefix-mode 1)
      (+wrap-line-mode 1)
      (+wrap-line-mode -1)
      ;; It was not ours to turn off.
      (should adaptive-wrap-prefix-mode))))

(ert-deftest helheim-essentials-wrap-line-width ()
  (let ((+wrap-line-width 72))
    (with-temp-buffer
      (prog-mode)
      (+wrap-line-mode 1)
      (should (eql visual-fill-column-width 72))
      (+wrap-line-mode -1)
      (should-not (local-variable-p 'visual-fill-column-width)))
    (with-temp-buffer
      (prog-mode)
      (setq-local visual-fill-column-width 100)
      (+wrap-line-mode 1)
      (+wrap-line-mode -1)
      (should (eql visual-fill-column-width 100)))))

(ert-deftest helheim-essentials-wrap-line-extra-indent ()
  (with-temp-buffer
    (emacs-lisp-mode)
    (insert "(defun f ()\n  \"a string\"\n  ;; a comment\n  (g))\n")
    (+wrap-line-mode 1)
    (let ((code (progn (goto-char (point-min)) (point)))
          (string (progn (search-forward "a str") (point)))
          (comment (progn (search-forward "a comm") (point)))
          (lisp-body-indent 2)
          (standard-indent 4))
      (let ((+wrap-line-extra-indent 'double))
        (should (= (+wrap-line--calc-extra-indent code) 4))
        (should (= (+wrap-line--calc-extra-indent string) 0))
        (should (= (+wrap-line--calc-extra-indent comment) 0)))
      (let ((+wrap-line-extra-indent 'single))
        (should (= (+wrap-line--calc-extra-indent code) 2)))
      (let ((+wrap-line-extra-indent 3))
        (should (= (+wrap-line--calc-extra-indent code) 3)))
      (let ((+wrap-line-extra-indent nil))
        (should (= (+wrap-line--calc-extra-indent code) 0)))
      (let ((+wrap-line-extra-indent 'single)
            (+wrap-line-indent-function (lambda () nil)))
        (should (= (+wrap-line--calc-extra-indent code) 0)))
      (let ((+wrap-line-extra-indent 'single)
            (+wrap-line-indent-variables nil))
        (should (= (+wrap-line--calc-extra-indent code) 4)))))
  (with-temp-buffer
    (text-mode)
    (insert "plain text\n")
    (+wrap-line-mode 1)
    (should (= (+wrap-line--calc-extra-indent (point-min)) 0))))

(ert-deftest helheim-essentials-wrap-line-advice-is-inert-elsewhere ()
  (with-temp-buffer
    (prog-mode)
    (+wrap-line-mode 1))
  (should (advice-member-p #'+wrap-line--adjust-extra-indent-a
                           'adaptive-wrap-fill-context-prefix))
  (with-temp-buffer
    (emacs-lisp-mode)
    (insert "  (foo bar)\n")
    (let ((adaptive-wrap-extra-indent 0))
      (should (equal (substring-no-properties
                      (adaptive-wrap-fill-context-prefix
                       (point-min) (point-max)))
                     "  ")))))

(ert-deftest helheim-essentials-wrap-line-global-mode-skips-ignored-modes ()
  (let ((+wrap-line-ignored-modes '(text-mode)))
    (with-temp-buffer
      (text-mode)
      (+wrap-line--initialize)
      (should-not +wrap-line-mode))
    (with-temp-buffer
      (prog-mode)
      (+wrap-line--initialize)
      (should +wrap-line-mode))))

(ert-deftest helheim-essentials-wrap-line-option-types ()
  (dolist (option '(+wrap-line-extra-indent +wrap-line-width
                    +wrap-line-ignored-modes +wrap-line-visual-modes
                    +wrap-line-text-modes +wrap-line-indent-variables
                    +wrap-line-indent-function))
    (should (get option 'custom-type))
    (should (widget-apply (widget-convert (get option 'custom-type))
                          :match (default-value option))))
  (should (widget-apply (widget-convert (get '+wrap-line-extra-indent
                                             'custom-type))
                        :match nil)))

;;; tab-bar

(ert-deftest helheim-essentials-tab-move-repeats-both-ways ()
  (let ((helheim-package-manager nil))
    (load "helheim-tab-bar" nil t))
  (unwind-protect
      (dolist (key '(">" "<"))
        (let ((command (keymap-lookup tab-bar-move-repeat-map key)))
          (should (commandp command))
          (should (eq (get command 'repeat-map) 'tab-bar-move-repeat-map))
          ;; The key under "C-w t" runs the very command that repeats.
          (should (eq (keymap-lookup hel-window-map (concat "t " key))
                      command))))
    (tab-bar-history-mode -1)
    (tab-bar-mode -1)))

;;; search

(ert-deftest helheim-essentials-consult-fd-program-is-looked-up-lazily ()
  (let ((helheim-package-manager nil))
    (load "helheim-search" nil t))
  (require 'consult)
  ;; A form, not a string: Consult evaluates it on each call.
  (should (consp (car consult-fd-args)))
  (should (widget-apply (widget-convert (get 'consult-fd-args 'custom-type))
                        :match consult-fd-args))
  (cl-letf (((symbol-function 'executable-find)
             (lambda (program &rest _) (equal program "fdfind"))))
    (should (equal (car (consult--build-args consult-fd-args)) "fdfind")))
  (cl-letf (((symbol-function 'executable-find) #'ignore))
    (should (equal (car (consult--build-args consult-fd-args)) "fd"))))

;;; ibuffer

(defvar ibuffer-formats)
(defvar ibuffer-filter-groups)
(defvar ibuffer-saved-filter-groups)
(defvar ibuffer-mode-map)
(declare-function ibuffer-included-in-filters-p "ibuf-ext")

(defmacro helheim-essentials-test--with-ibuffer-module (&rest body)
  "Load the Ibuffer module and run BODY."
  (declare (indent 0))
  `(progn
     (let ((helheim-package-manager nil))
       (load "helheim-ibuffer" nil t))
     (require 'ibuffer)
     ,@body))

(defun helheim-essentials-test--projects (&rest roots)
  "Return fake transient projects for ROOTS."
  (mapcar (lambda (root) (cons 'transient root)) roots))

(ert-deftest helheim-essentials-ibuffer-project-groups-quote-the-root ()
  (helheim-essentials-test--with-ibuffer-module
    (cl-letf (((symbol-function 'helheim-opened-projects)
               (lambda ()
                 (helheim-essentials-test--projects
                  "/home/u/c++/" "/home/u/c++/sub[1]" "/home/u/proj/"))))
      (let* ((helheim-ibuffer-extra-filter-groups '(("Files" (visiting-file))))
             (groups (helheim-ibuffer-project-filter-groups))
             (regexps (mapcar (lambda (group)
                                (alist-get 'directory (cdr group)))
                              (butlast groups))))
        ;; Longest root first, the extra groups last.
        (should (equal (mapcar (lambda (re) (string-match-p re "x") re) regexps)
                       (list (concat "\\`" (regexp-quote "/home/u/c++/sub[1]/"))
                             (concat "\\`" (regexp-quote "/home/u/proj/"))
                             (concat "\\`" (regexp-quote "/home/u/c++/")))))
        (should (equal (car (last groups)) '("Files" (visiting-file))))
        (with-temp-buffer
          (setq default-directory "/home/u/c++/src/")
          (should (ibuffer-included-in-filters-p
                   (current-buffer) `((directory . ,(nth 2 regexps)))))
          (should-not (ibuffer-included-in-filters-p
                       (current-buffer) `((directory . ,(nth 1 regexps)))))
          ;; Not anchored anywhere but at the start.
          (setq default-directory "/x/home/u/c++/src/")
          (should-not (ibuffer-included-in-filters-p
                       (current-buffer) `((directory . ,(nth 2 regexps))))))))))

(ert-deftest helheim-essentials-ibuffer-open-buffer-follows-new-projects ()
  (helheim-essentials-test--with-ibuffer-module
    (let ((roots (list "/tmp/one/"))
          (ibuffer-saved-filter-groups nil))
      (cl-letf (((symbol-function 'helheim-opened-projects)
                 (lambda ()
                   (apply #'helheim-essentials-test--projects roots))))
        (with-temp-buffer
          (ibuffer-mode)
          (helheim-ibuffer-update-project-filter-groups)
          ;; What `ibuffer-switch-to-saved-filter-groups' does.
          (setq ibuffer-filter-groups
                (cdr (assoc "Project" ibuffer-saved-filter-groups)))
          (let ((count (length ibuffer-filter-groups)))
            (push "/tmp/two/" roots)
            (helheim-ibuffer-update-project-filter-groups)
            (should (= (length ibuffer-filter-groups) (1+ count)))
            ;; Also after another Ibuffer buffer replaced the saved groups.
            (with-temp-buffer
              (ibuffer-mode)
              (helheim-ibuffer-update-project-filter-groups))
            (push "/tmp/three/" roots)
            (helheim-ibuffer-update-project-filter-groups)
            (should (= (length ibuffer-filter-groups) (+ 2 count)))))
        ;; Groups the user chose are left alone.
        (with-temp-buffer
          (ibuffer-mode)
          (setq ibuffer-filter-groups '(("Mine" (mode . text-mode))))
          (helheim-ibuffer-update-project-filter-groups)
          (should (equal ibuffer-filter-groups
                         '(("Mine" (mode . text-mode))))))))))

(ert-deftest helheim-essentials-ibuffer-remote-buffers-are-not-probed ()
  (helheim-essentials-test--with-ibuffer-module
    (let (probed)
      (cl-letf (((symbol-function 'project-current)
                 (lambda (&rest _) (push default-directory probed) nil)))
        (with-temp-buffer
          (rename-buffer "helheim-essentials-remote" t)
          (setq default-directory "/ssh:nowhere.invalid:/tmp/")
          (helheim-opened-projects)
          (should-not (member default-directory probed)))))))

(ert-deftest helheim-essentials-ibuffer-options ()
  (helheim-essentials-test--with-ibuffer-module
    (dolist (option '(helheim-ibuffer-group-by-project
                      helheim-ibuffer-not-project-buffer-filters
                      helheim-ibuffer-format-project-group-name
                      helheim-ibuffer-extra-filter-groups
                      helheim-ibuffer-name-column-width))
      (should (eq (get option 'custom-group) nil))
      (should (assq option (get 'helheim-ibuffer 'custom-group)))
      (should-not (string-match-p "TODO" (documentation-property
                                          option 'variable-documentation)))
      (should (widget-apply (widget-convert (get option 'custom-type))
                            :match (default-value option))))
    ;; The width option drives the layout until the user sets a layout.
    (let ((ibuffer-formats (helheim-ibuffer-formats))
          (width helheim-ibuffer-name-column-width))
      (unwind-protect
          (progn
            (setopt helheim-ibuffer-name-column-width 40)
            (should (member '(helheim-name 40 40 :left :elide)
                            (car ibuffer-formats)))
            (setq ibuffer-formats '((mark " " name)))
            (setopt helheim-ibuffer-name-column-width 30)
            (should (equal ibuffer-formats '((mark " " name)))))
        (setopt helheim-ibuffer-name-column-width width)))))

(ert-deftest helheim-essentials-ibuffer-help-key-without-casual ()
  (helheim-essentials-test--with-ibuffer-module
    (cl-letf (((symbol-function 'casual-ibuffer-tmenu) nil))
      (should (eq (keymap-lookup ibuffer-mode-map "?") 'describe-mode)))
    (cl-letf (((symbol-function 'casual-ibuffer-tmenu) #'ignore))
      (should (eq (keymap-lookup ibuffer-mode-map "?")
                  'casual-ibuffer-tmenu)))))

(ert-deftest helheim-essentials-ibuffer-casual-menus-open ()
  "The Casual menus on \\`?' open while \\`SPC' is Transient's own prefix.
Each has a suffix on \\`SPC', which Transient cannot bind then; the
module moves it to \\`+'."
  (skip-unless (and (locate-library "casual-ibuffer")
                    (locate-library "transient")))
  (require 'transient)
  ;; As helheim-core.el sets it, before Casual is loaded.
  (setq transient-common-command-prefix "SPC")
  (helheim-essentials-test--with-ibuffer-module
    (require 'casual-ibuffer)
    (require 'casual-ibuffer-filter)
    (dolist (menu '(casual-ibuffer-tmenu casual-ibuffer-filter-tmenu))
      (ert-info ((format "Menu: %s" menu))
        (should (memq 'ibuffer-filter-chosen-by-completion
                      (flatten-tree (transient-get-suffix menu "+"))))
        (should-error (transient-get-suffix menu "SPC"))
        (with-temp-buffer
          (ibuffer-mode)
          (unwind-protect
              (progn (transient-setup menu)
                     (should (eq (eieio-oref transient--prefix 'command) menu)))
            (transient--emergency-exit)))))))

;;; dired

(defvar dired-listing-switches)
(defvar dired-mode-map)
(defvar dired-vc-rename-file)
(defvar insert-directory-program)
(defvar ls-lisp-use-insert-directory-program)
(defvar helheim-dired-listing-switches)
(defvar helheim-dired-portable-listing-switches)
(defvar helheim-id-format)
(defvar helheim-file-id-regexp)

(defmacro helheim-essentials-test--with-dired-module (&rest body)
  "Load the Dired module and run BODY."
  (declare (indent 0))
  `(progn
     ;; The two options of helheim-core.el that the module reads.
     (unless (boundp 'helheim-id-format)
       (setq helheim-id-format "%Y%m%dT%H%M%S"
             helheim-file-id-regexp
             "\\`\\([0-9]\\{8\\}T[0-9]\\{6\\}\\)--"))
     ;; Without a package manager nothing loads the autoloads of the
     ;; packages; the module calls this one when Dired is loaded.
     (unless (fboundp 'diredfl-global-mode)
       (load "diredfl-autoloads" nil t))
     (let ((helheim-package-manager nil))
       (load "helheim-dired" nil t))
     (require 'dired)
     (require 'dired-aux)
     ,@body))

(defmacro helheim-essentials-test--with-listing (gnu-programs &rest body)
  "Run BODY as if only GNU-PROGRAMS were GNU versions of `ls'.
The options that `helheim-dired-setup-listing' sets are restored."
  (declare (indent 1))
  `(let ((saved (mapcar (lambda (symbol)
                          (list symbol (default-value symbol)
                                (get symbol 'saved-value)
                                (get symbol 'customized-value)))
                        (progn
                          (require 'ls-lisp)
                          '(dired-listing-switches insert-directory-program
                            ls-lisp-use-insert-directory-program)))))
     (unwind-protect
         (cl-letf (((symbol-function 'helheim-dired--gnu-ls-p)
                    (lambda (program) (member program ,gnu-programs)))
                   ((symbol-function 'executable-find)
                    (lambda (program &rest _)
                      (and (equal program "gls") "/opt/bin/gls"))))
           (dolist (entry saved)
             (put (car entry) 'saved-value nil)
             (put (car entry) 'customized-value nil)
             (set-default (car entry)
                          (eval (car (get (car entry) 'standard-value)) t)))
           ,@body)
       (pcase-dolist (`(,symbol ,value ,saved-value ,customized) saved)
         (set-default symbol value)
         (put symbol 'saved-value saved-value)
         (put symbol 'customized-value customized)))))

(ert-deftest helheim-essentials-dired-listing-follows-the-ls-at-hand ()
  (helheim-essentials-test--with-dired-module
    (helheim-essentials-test--with-listing (list insert-directory-program)
      (should (eq (helheim-dired-setup-listing) 'gnu))
      (should (equal dired-listing-switches helheim-dired-listing-switches)))
    (helheim-essentials-test--with-listing '("/opt/bin/gls")
      (should (eq (helheim-dired-setup-listing) 'gls))
      (should (equal insert-directory-program "/opt/bin/gls"))
      (should (equal dired-listing-switches helheim-dired-listing-switches)))
    (helheim-essentials-test--with-listing nil
      (should (eq (helheim-dired-setup-listing) 'ls-lisp))
      (should-not ls-lisp-use-insert-directory-program)
      (should (equal dired-listing-switches
                     helheim-dired-portable-listing-switches))
      (should-not (string-search "--" dired-listing-switches))
      ;; Emacs can list a directory with these switches on its own.
      (let ((dir (make-temp-file "helheim-dired" t)))
        (unwind-protect
            (progn
              (make-directory (expand-file-name "zdir" dir))
              (write-region "" nil (expand-file-name "afile" dir) nil 'silent)
              (with-temp-buffer
                (insert-directory (file-name-as-directory dir)
                                  dired-listing-switches nil t)
                (should (< (progn (goto-char (point-min))
                                  (search-forward "zdir") (point))
                           (progn (goto-char (point-min))
                                  (search-forward "afile") (point))))))
          (delete-directory dir t))))
    ;; A choice made with `setopt' is kept.
    (helheim-essentials-test--with-listing (list insert-directory-program)
      (setopt dired-listing-switches "-la")
      (helheim-dired-setup-listing)
      (should (equal dired-listing-switches "-la")))))

(ert-deftest helheim-essentials-dired-probe-recognizes-ls ()
  (helheim-essentials-test--with-dired-module
    (should-not (helheim-dired--gnu-ls-p nil))
    (should-not (helheim-dired--gnu-ls-p "/nonexistent/helheim-ls"))
    (skip-unless (executable-find "false"))
    (should-not (helheim-dired--gnu-ls-p (executable-find "false")))))

(ert-deftest helheim-essentials-dired-creation-time-may-be-unknown ()
  (helheim-essentials-test--with-dired-module
    (cl-letf (((symbol-function 'process-lines) (lambda (&rest _) '("-"))))
      (should-not (helheim-dired--file-creation-time "/tmp/x")))
    (cl-letf (((symbol-function 'process-lines) (lambda (&rest _) '("0"))))
      (should-not (helheim-dired--file-creation-time "/tmp/x")))
    (cl-letf (((symbol-function 'process-lines)
               (lambda (&rest _) (error "No stat here"))))
      (should-not (helheim-dired--file-creation-time "/tmp/x")))
    (cl-letf (((symbol-function 'process-lines)
               (lambda (&rest _) (error "Must not run for a remote file"))))
      (should-not (helheim-dired--file-creation-time "/ssh:nowhere.invalid:/x")))
    (cl-letf (((symbol-function 'process-lines)
               (lambda (&rest _) '("86400"))))
      (should (time-equal-p (helheim-dired--file-creation-time "/tmp/x")
                            86400)))))

(ert-deftest helheim-essentials-dired-add-id-renames-file-and-buffer ()
  (helheim-essentials-test--with-dired-module
    (let* ((dir (file-name-as-directory (make-temp-file "helheim-dired" t)))
           (file (expand-file-name "note.txt" dir))
           (other (expand-file-name "other.txt" dir))
           (time (encode-time '(7 6 5 4 3 2001 nil nil t)))
           (dired-vc-rename-file nil)
           (process-environment (cons "TZ=UTC0" process-environment))
           buffer)
      (unwind-protect
          (cl-letf (((symbol-function 'helheim-dired--file-creation-time)
                     #'ignore))
            (write-region "x" nil file nil 'silent)
            (write-region "y" nil other nil 'silent)
            (set-file-times file time)
            (set-file-times other time)
            (setq buffer (find-file-noselect file))
            (let* ((expected (expand-file-name "20010304T050607--note.txt" dir))
                   (newname (with-environment-variables (("TZ" "UTC0"))
                              (helheim-file-add-id file))))
              (should (equal newname expected))
              (should (file-exists-p expected))
              (should-not (file-exists-p file))
              ;; The visiting buffer follows the file.
              (should (equal (buffer-file-name buffer) expected))
              (should (equal (helheim-dired-file-id newname) "20010304T050607"))
              ;; A taken ID is bumped by one second.
              (should (equal (file-name-nondirectory
                              (with-environment-variables (("TZ" "UTC0"))
                                (progn
                                  (rename-file other
                                               (expand-file-name "note.txt" dir))
                                  (helheim-file-add-id
                                   (expand-file-name "note.txt" dir)))))
                             "20010304T050608--note.txt"))))
        (when (buffer-live-p buffer) (kill-buffer buffer))
        (delete-directory dir t)))))

(ert-deftest helheim-essentials-dired-add-id-reports-failures ()
  (helheim-essentials-test--with-dired-module
    (let (done (inhibit-message t))
      (cl-letf (((symbol-function 'dired-get-marked-files)
                 (lambda (&rest _) '("/tmp/a" "/tmp/b" "/tmp/20010304T050607--c")))
                ((symbol-function 'dired-revert) #'ignore)
                ((symbol-function 'helheim-file-add-id)
                 (lambda (file)
                   (if (equal file "/tmp/a")
                       (error "Boom")
                     (push file done)))))
        (should (string-match-p
                 "a: Boom"
                 (funcall-interactively #'helheim-dired-do-add-id)))
        ;; The loop went on after the failure and skipped the file with an ID.
        (should (equal done '("/tmp/b")))))))

(ert-deftest helheim-essentials-dired-keys ()
  (helheim-essentials-test--with-dired-module
    (should (eq (keymap-lookup dired-mode-map "g r") 'revert-buffer))
    (should (eq (keymap-lookup dired-mode-map "g R") 'dired-do-redisplay))
    (should (eq (keymap-lookup dired-mode-map "C-c s n") 'fd-name-dired))
    ;; The command exists in the package that the module installs.
    (when (require 'fd-dired nil t)
      (should (commandp 'fd-name-dired)))))

;;; embark and corfu keys

(defvar helheim-embark-act-keys)
(defvar corfu-map)

(ert-deftest helheim-essentials-embark-act-has-a-terminal-key ()
  (let ((helheim-package-manager nil))
    (load "helheim-embark" nil t))
  (let ((keys helheim-embark-act-keys))
    (should (member "C-<m>" keys))
    ;; At least one key that every terminal can send.
    (should (seq-some (lambda (key) (not (string-search "<" key))) keys))
    (dolist (key keys)
      (should (eq (keymap-lookup global-map key) 'embark-act)))
    ;; The terminal key also reaches Embark where Hel's structural editing
    ;; modes are on: they bind \`M-o', the first choice for this key.
    ;; hel-org binds its keys in `org-mode-map' when it is loaded; Hel
    ;; picks them up when the buffer enters a state.
    (when (locate-library "hel-org")
      (require 'org-archive) ; Org's development branch needs it first.
      (require 'hel-org))
    (when (locate-library "hel-paredit")
      (require 'hel-paredit))
    (dolist (mode '(org-mode emacs-lisp-mode))
      (with-temp-buffer
        (funcall mode)
        (hel-local-mode)
        (when (and (eq mode 'emacs-lisp-mode) (featurep 'hel-paredit))
          (hel-paredit-mode)
          (hel-normal-state 1))
        (ert-info ((format "Mode: %s" mode))
          (should (eq hel-state 'normal))
          (should (eq (key-binding (kbd (car (last keys)))) 'embark-act)))))
    (should (widget-apply (widget-convert (get 'helheim-embark-act-keys
                                               'custom-type))
                          :match keys))
    (unwind-protect
        (progn
          (setopt helheim-embark-act-keys '("C-c M-e"))
          (should (eq (keymap-lookup global-map "C-c M-e") 'embark-act))
          (dolist (key keys)
            (should-not (eq (keymap-lookup global-map key) 'embark-act))))
      (setopt helheim-embark-act-keys keys)
      (should-not (keymap-lookup global-map "C-c M-e")))))

(defvar embark-indicators)

(ert-deftest helheim-essentials-embark-prompter-drops-which-key-indicator ()
  (skip-unless (locate-library "embark"))
  (require 'embark)
  (require 'which-key)
  (load "helheim-embark-lib" nil t)
  (let ((embark-indicators (list #'+embark-which-key-indicator 'other))
        seen)
    (cl-letf (((symbol-function 'which-key--hide-popup-ignore-command)
               #'ignore))
      (+embark-hide-which-key-indicator
       (lambda () (setq seen embark-indicators))))
    (should (equal seen '(other)))))

(ert-deftest helheim-essentials-corfu-minibuffer-key-for-terminals ()
  (skip-unless (locate-library "corfu"))
  ;; The module calls autoloaded commands of these packages.
  (require 'corfu)
  (require 'corfu-history)
  (require 'corfu-popupinfo)
  (require 'cape nil t)
  (let ((helheim-package-manager nil))
    (load "helheim-completion" nil t))
  (unwind-protect
      (progn
        (should (eq (keymap-lookup corfu-map "M-m") '+corfu-move-to-minibuffer))
        (should (eq (keymap-lookup corfu-map "C-h")
                    'corfu-info-documentation)))
    (when (bound-and-true-p global-corfu-mode)
      (global-corfu-mode -1))))

;;; modeline

(defvar helheim-modeline-font)
(defvar helheim-modeline-font-faces)

(ert-deftest helheim-essentials-modeline-font ()
  (skip-unless (locate-library "doom-modeline"))
  (let ((helheim-package-manager nil))
    (load "helheim-modeline" nil t))
  (unwind-protect
      (let (calls (graphic nil))
        (cl-letf (((symbol-function 'display-graphic-p)
                   (lambda (&rest _) graphic))
                  ((symbol-function 'set-face-font)
                   (lambda (face font &rest _) (push (cons face font) calls)))
                  ((symbol-function 'face-font)
                   (lambda (&rest _) "Mono-12")))
          (should (eq helheim-modeline-font 'fixed-pitch))
          ;; Nothing happens in a terminal or in a daemon without a frame.
          (helheim-modeline-apply-font)
          (should-not calls)
          (setq graphic t)
          (helheim-modeline-apply-font)
          (should (equal (alist-get 'mode-line calls) "Mono-12"))
          (should (equal (alist-get 'header-line calls) "Mono-12"))
          (should (= (length calls)
                     (seq-count #'facep helheim-modeline-font-faces)))
          ;; A font of the user's choice, applied when the option is set.
          (setq calls nil)
          (setopt helheim-modeline-font "Noto Sans-13")
          (should (equal (alist-get 'mode-line calls) "Noto Sans-13"))
          ;; nil leaves the faces alone.
          (setq calls nil)
          (setopt helheim-modeline-font nil)
          (helheim-modeline-apply-font)
          (should-not calls)))
    (setq-default helheim-modeline-font 'fixed-pitch)
    (doom-modeline-mode -1))
  (should (memq 'helheim-modeline-apply-font server-after-make-frame-hook))
  (should (memq 'helheim-modeline-apply-font enable-theme-functions)))

;;; outline

(defvar helheim-outline-modes)

(ert-deftest helheim-essentials-outline-modes-drive-the-hooks ()
  (skip-unless (and (locate-library "outli") (locate-library "blackout")))
  (require 'outli)
  (require 'blackout)
  (let ((helheim-package-manager nil))
    (load "helheim-outline" nil t))
  (let ((modes helheim-outline-modes)
        (text-mode-hook nil))
    (should (equal modes '(emacs-lisp-mode)))
    (should (memq 'outli-mode emacs-lisp-mode-hook))
    (unwind-protect
        (progn
          (setopt helheim-outline-modes '(text-mode))
          (should (memq 'outli-mode text-mode-hook))
          (should-not (memq 'outli-mode emacs-lisp-mode-hook)))
      (setopt helheim-outline-modes modes))
    (should (memq 'outli-mode emacs-lisp-mode-hook))
    (should-not (memq 'outli-mode text-mode-hook))))

(ert-deftest helheim-essentials-outline-waits-for-the-package ()
  "The hooks must not call `outli-mode' before it is installed."
  (skip-unless (and (locate-library "outli") (locate-library "blackout")))
  (require 'outli)
  (require 'blackout)
  (let ((helheim-package-manager nil))
    (load "helheim-outline" nil t))
  (let ((modes helheim-outline-modes)
        (text-mode-hook nil))
    (unwind-protect
        (cl-letf (((symbol-function 'outli-mode) nil))
          (setopt helheim-outline-modes '(text-mode))
          (should-not (memq 'outli-mode text-mode-hook)))
      (setopt helheim-outline-modes modes))))

;;; fill-paragraph

(defvar +flex-fill-paragraph-max-extra)
(defvar +flex-fill-paragraph-verbose)

(ert-deftest helheim-essentials-flex-fill-paragraph-widens-on-repeat ()
  (require 'fill-paragraph)
  (with-temp-buffer
    (text-mode)
    (setq-local fill-column 20)
    (insert "aaaa bbbb cccc dddd eeee ffff gggg hhhh")
    (let ((+flex-fill-paragraph-verbose nil)
          (this-command '+flex-fill-paragraph)
          (last-command nil))
      (+flex-fill-paragraph)
      (should (equal (buffer-string)
                     "aaaa bbbb cccc dddd\neeee ffff gggg hhhh"))
      ;; Repeated: the column grows until the text changes.
      (setq last-command '+flex-fill-paragraph)
      (+flex-fill-paragraph)
      (should (equal (buffer-string)
                     "aaaa bbbb cccc dddd eeee\nffff gggg hhhh"))
      (should (= fill-column 20))
      ;; A limit too small to reach the next change: start over.
      (let ((+flex-fill-paragraph-max-extra 1))
        (+flex-fill-paragraph)
        (should (equal (buffer-string)
                       "aaaa bbbb cccc dddd\neeee ffff gggg hhhh"))))))

(provide 'helheim-essentials-test)
;;; helheim-essentials-test.el ends here
