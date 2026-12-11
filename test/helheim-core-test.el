;;; helheim-core-test.el --- Tests for Helheim's core files -*- lexical-binding: t; -*-
;;; Commentary:
;;
;; Tests for user-lisp/helheim/00-core/ (except the setup macro, which has
;; its own suite in helheim-setup-test.el) and 00-keybindings/.
;;
;; helheim-core.el and helheim-elpaca.el install packages when loaded, so
;; they are not loaded here: the tests read the definitions they need out
;; of the files and evaluate those alone.
;;
;;   bash test/run-ert.sh helheim-core
;;
;;; Code:

(require 'ert)
(require 'cl-lib)
(require 'helheim-lib)

;; Defined by evaluating forms read from the core files; see the Commentary.
(declare-function helheim-elpaca-recipe-override "helheim-elpaca")
(declare-function helheim-hel-collection-init "helheim-core")
(declare-function helheim-latex-fragtog-h "helheim-latex")

(defconst helheim-core-test--root
  (expand-file-name ".." (file-name-directory (or load-file-name
                                                  buffer-file-name)))
  "The root directory of the configuration.")

(defun helheim-core-test--file (name)
  "Return the absolute name of the file NAME under user-lisp/helheim/."
  (expand-file-name (concat "user-lisp/helheim/" name)
                    helheim-core-test--root))

(defun helheim-core-test--form (file head name)
  "Return the top-level form (HEAD NAME ...) of FILE."
  (with-temp-buffer
    (insert-file-contents (helheim-core-test--file file))
    (let (found)
      (condition-case nil
          (while (not found)
            (let ((form (read (current-buffer))))
              (when (and (eq (car-safe form) head)
                         (eq (cadr form) name))
                (setq found form))))
        (end-of-file nil))
      (or found
          (ert-fail (format "No (%s %s ...) in %s" head name file))))))

;;; Customize group and package manager option

(ert-deftest helheim-core-customize-group ()
  "The `helheim' group has a string prefix and a parent group."
  (let ((form (helheim-core-test--form "00-core/helheim-core.el"
                                       'defgroup 'helheim)))
    (should (stringp (plist-get (nthcdr 4 form) :prefix)))
    (should (plist-get (nthcdr 4 form) :group))))

(ert-deftest helheim-core-package-manager-type ()
  "The option's type accepts the two managers and nothing else."
  (let* ((form (helheim-core-test--form "00-core/helheim-core.el"
                                        'defcustom 'helheim-package-manager))
         (type (eval (plist-get (cddddr form) :type) t)))
    (require 'wid-edit)
    (should (widget-apply (widget-convert type) :match 'elpaca))
    (should (widget-apply (widget-convert type) :match 'straight))
    (should-not (widget-apply (widget-convert type) :match 'bogus))))

;;; Package recipes under Elpaca

(ert-deftest helheim-core-elpaca-recipe-override ()
  "`helheim-package-recipes' is consulted when Elpaca computes a recipe."
  (eval (helheim-core-test--form "00-core/helheim-elpaca.el"
                                 'defun 'helheim-elpaca-recipe-override)
        t)
  (defvar helheim-package-recipes)
  (let ((helheim-package-recipes
         '((hel-collection :host github :repo "me/hel-collection"
                           :branch "testing"))))
    ;; Elpaca names the package with a string.
    (let ((override (helheim-elpaca-recipe-override
                     '(:package "hel-collection" :repo "x/hel-collection"))))
      (should (equal override '(:host github :repo "me/hel-collection"
                                :branch "testing")))
      ;; Elpaca may modify what it gets: it must be a copy.
      (should-not (eq override (cdar helheim-package-recipes))))
    (should-not (helheim-elpaca-recipe-override '(:package "dash")))
    (should-not (helheim-elpaca-recipe-override '(:repo "x/y"))))
  ;; Works before helheim-setup.el has defined the option.
  (let ((helheim-package-recipes nil))
    (should-not (helheim-elpaca-recipe-override '(:package "dash")))))

;;; hel-collection modes

(ert-deftest helheim-core-hel-collection-modes ()
  "The two options select what `hel-collection-init' receives."
  (dolist (name '(helheim-hel-collection-modes
                  helheim-hel-collection-excluded-modes))
    (eval (helheim-core-test--form "00-core/helheim-core.el" 'defcustom name)
          t))
  (eval (helheim-core-test--form "00-core/helheim-core.el"
                                 'defun 'helheim-hel-collection-init)
        t)
  (defvar helheim-hel-collection-modes)
  (defvar helheim-hel-collection-excluded-modes)
  (let (calls)
    (cl-letf (((symbol-function 'hel-collection-init)
               (lambda (&rest args) (push args calls)))
              ((symbol-function 'hel-collection-modes)
               (lambda () (list 'dired 'magit 'org))))
      ;; The defaults keep the upstream call: no argument at all.
      (let ((helheim-hel-collection-modes t)
            (helheim-hel-collection-excluded-modes nil))
        (helheim-hel-collection-init))
      (let ((helheim-hel-collection-modes t)
            (helheim-hel-collection-excluded-modes '(magit)))
        (helheim-hel-collection-init))
      (let ((helheim-hel-collection-modes '(dired magit))
            (helheim-hel-collection-excluded-modes '(magit)))
        (helheim-hel-collection-init)))
    (should (equal (nreverse calls)
                   '(nil ((dired org)) ((dired)))))))

;;; Autoloads

(ert-deftest helheim-core-regenerate-autoloads-forgets-renamed-files ()
  "Autoloads of a renamed file are dropped, not left pointing at the old name."
  (defvar user-lisp-directory)
  (let* ((user-lisp-directory (file-name-as-directory
                               (make-temp-file "helheim-user-lisp" t)))
         (autoloads (expand-file-name ".user-lisp-autoloads.el"
                                      user-lisp-directory))
         (old (expand-file-name "sub/old-name.el" user-lisp-directory))
         (new (expand-file-name "sub/new-name.el" user-lisp-directory))
         (inhibit-message t))
    (unwind-protect
        (progn
          (make-directory (file-name-directory old))
          (with-temp-file old
            (insert ";;; -*- lexical-binding: t -*-\n"
                    ";;;###autoload\n"
                    "(defun helheim-core-test--autoloaded () (interactive) 1)\n"))
          (helheim-regenerate-autoloads)
          (should (equal (cadr (symbol-function 'helheim-core-test--autoloaded))
                         "sub/old-name"))
          (should-not (helheim--autoloads-stale-p autoloads))
          (rename-file old new)
          (should (helheim--autoloads-stale-p autoloads))
          (helheim-regenerate-autoloads)
          (should-not (helheim--autoloads-stale-p autoloads))
          (should (equal (cadr (symbol-function 'helheim-core-test--autoloaded))
                         "sub/new-name"))
          (with-temp-buffer
            (insert-file-contents autoloads)
            (should-not (search-forward "old-name" nil t))))
      (fmakunbound 'helheim-core-test--autoloaded)
      (delete-directory user-lisp-directory t))))

;;; Themes

(ert-deftest helheim-core-load-theme-replaces-the-current-theme ()
  (let ((custom-enabled-themes nil)
        (helheim-single-theme t))
    (unwind-protect
        (progn
          (load-theme 'tango t)
          (load-theme 'wombat t)
          (should (equal custom-enabled-themes '(wombat))))
      (mapc #'disable-theme custom-enabled-themes))))

(ert-deftest helheim-core-load-theme-no-enable-keeps-the-current-theme ()
  "Loading a theme without enabling it must not strip the enabled one."
  (let ((custom-enabled-themes nil)
        (helheim-single-theme t))
    (unwind-protect
        (progn
          (load-theme 'tango t)
          (load-theme 'wombat t t)
          (should (equal custom-enabled-themes '(tango))))
      (mapc #'disable-theme custom-enabled-themes))))

(ert-deftest helheim-core-load-theme-can-stack-themes ()
  (let ((custom-enabled-themes nil)
        (helheim-single-theme nil))
    (unwind-protect
        (progn
          (load-theme 'tango t)
          (load-theme 'wombat t)
          (should (equal custom-enabled-themes '(wombat tango))))
      (mapc #'disable-theme custom-enabled-themes))))

;;; Customize groups

(ert-deftest helheim-core-lazy-groups-are-found-from-the-helheim-group ()
  "Three libraries define their group only when a command loads them.
Their autoloads tell Customize which file to load, so that the group
`helheim' lists them without that."
  (skip-unless (locate-library "edit-indirect"))
  (let* ((directory (make-temp-file "helheim-core-test-autoloads" t))
         ;; A new file: `loaddefs-generate' skips sources older than it.
         (autoloads (expand-file-name "autoloads.el" directory))
         (groups '(helheim-edit-indirect helheim-fill-paragraph
                   helheim-wrap-line)))
    (unwind-protect
        (let ((inhibit-message t))
          (loaddefs-generate
           (mapcar #'helheim-core-test--file
                   '("edit-indirect" "fill-paragraph" "wrap-line-mode"))
           autoloads)
          (load autoloads nil t)
          (dolist (group groups)
            (should (get group 'custom-loads)))
          (custom-load-symbol 'helheim)
          (dolist (group groups)
            (should (assq group (get 'helheim 'custom-group))))
          (dolist (option '(helheim-edit-indirect-dedent
                            +flex-fill-paragraph-max-extra
                            +wrap-line-width))
            (should (custom-variable-p option))))
      (delete-directory directory t))))

;;; Startup colors

(defvar helheim-startup-colors-file)
(declare-function helheim--startup-colors nil)

(ert-deftest helheim-core-startup-colors-round-trip ()
  "What `helheim-save-startup-colors' writes, early-init.el reads back."
  (eval (helheim-core-test--form "../../early-init.el"
                                 'defun 'helheim--startup-colors)
        t)
  (let ((helheim-startup-colors-file (make-temp-file "startup-colors")))
    (unwind-protect
        (progn
          ;; Batch Emacs has no graphical frame: nothing is written.
          (helheim-save-startup-colors 'some-theme)
          (should-not (helheim--startup-colors))
          (cl-letf (((symbol-function 'display-graphic-p) (lambda (&rest _) t))
                    ((symbol-function 'face-background)
                     (lambda (&rest _) "#2c2e34"))
                    ((symbol-function 'face-foreground)
                     (lambda (&rest _) "#e2e2e3")))
            (helheim-save-startup-colors 'some-theme)
            (should (equal (helheim--startup-colors)
                           '((background-color . "#2c2e34")
                             (foreground-color . "#e2e2e3"))))
            ;; No file name: no error.
            (let ((helheim-startup-colors-file nil))
              (helheim-save-startup-colors))))
      (delete-file helheim-startup-colors-file))))

(ert-deftest helheim-core-startup-colors-are-saved-by-the-example-init ()
  (with-temp-buffer
    (insert-file-contents
     (expand-file-name "init.example.el" helheim-core-test--root))
    (should (re-search-forward
             "^(add-hook 'enable-theme-functions #'helheim-save-startup-colors)"
             nil t))
    ;; Before the first theme is loaded.
    (should (re-search-forward "^ *(load-theme " nil t))))

;;; Backup file names

(ert-deftest helheim-core-ensure-option-value ()
  "A module that needs an option of an unloaded library keeps the user's
value: one already set, or one saved with Customize."
  (let ((variable (make-symbol "helheim-core-test-option")))
    ;; Nothing set: the library's default.
    (should (equal (helheim-ensure-option-value variable "default")
                   "default"))
    (should (equal (symbol-value variable) "default"))
    ;; Already set, for example with `setopt' in the init file.
    (should (equal (helheim-ensure-option-value variable "other")
                   "default")))
  (let ((variable (make-symbol "helheim-core-test-option")))
    ;; Saved with Customize, as `custom-set-variables' records it while
    ;; the library is not loaded.
    (put variable 'saved-value '((concat "sa" "ved")))
    (should (equal (helheim-ensure-option-value variable "default") "saved"))
    (should (equal (symbol-value variable) "saved")))
  (let ((variable (make-symbol "helheim-core-test-option")))
    ;; A saved expression that fails does not stop the module.
    (put variable 'saved-value '((error "Broken")))
    (should (equal (helheim-ensure-option-value variable "default")
                   "default"))))

(ert-deftest helheim-core-org-directory-saved-with-customize-is-kept ()
  "No Org module binds `org-directory' with a default of its own: Org\='s
`defcustom' keeps a bound value, so a value saved with Customize would
be ignored without a message."
  (dolist (file (directory-files-recursively
                 (helheim-core-test--file "org-mode/") "\\.el\\'"))
    (ert-info ((format "File: %s" file))
      (with-temp-buffer
        (insert-file-contents file)
        (should-not (re-search-forward
                     "^(defvar org-directory[ \t\n]+[^) \t\n]" nil t))))))

(ert-deftest helheim-core-latex-previews-do-not-depend-on-org-fragtog ()
  "org-fragtog is for Org 9 only.  Its `setup' form only installs it, so
that listing it in `helheim-disabled-packages' leaves the preview setup
of Org 10 in place; and on Org 9 a missing package is not an error."
  (should (equal (helheim-core-test--form "latex/helheim-latex.el"
                                          'setup 'org-fragtog)
                 '(setup org-fragtog (:install t))))
  (should (equal (helheim-core-test--form "latex/helheim-latex.el"
                                          'setup 'org)
                 '(setup org (:after-load (helheim-latex-setup-preview)))))
  (let ((hook (helheim-core-test--form "latex/helheim-latex.el"
                                       'defun 'helheim-latex-fragtog-h))
        (called nil))
    (eval hook t)
    (cl-letf (((symbol-function 'org-fragtog-mode) nil))
      (funcall 'helheim-latex-fragtog-h)
      (should-not called))
    (cl-letf (((symbol-function 'org-fragtog-mode)
               (lambda (&rest _) (setq called t))))
      (funcall 'helheim-latex-fragtog-h)
      (should called))))

(ert-deftest helheim-core-hashed-backup-file-name ()
  "A backup that goes to an absolute directory gets a 40-character hash name."
  (let* ((directory (file-name-as-directory
                     (make-temp-file "helheim-backup" t)))
         (file "/home/someone/a/rather/deep/path/file.txt"))
    (unwind-protect
        (progn
          (let* ((backup-directory-alist `(("." . ,directory)))
                 (backup (helheim-make-hashed-backup-file-name-a
                          #'make-backup-file-name-1 file)))
            (should (equal (file-name-directory backup) directory))
            (should (string-match-p "\\`[0-9a-f]\\{40\\}\\'"
                                    (file-name-nondirectory backup)))
            ;; Stable, and different for a different file.
            (should (equal backup
                           (helheim-make-hashed-backup-file-name-a
                            #'make-backup-file-name-1 file)))
            (should-not (equal backup
                               (helheim-make-hashed-backup-file-name-a
                                #'make-backup-file-name-1
                                (concat file ".other")))))
          ;; The alist's regexp decides, not the directory name.
          (let ((backup-directory-alist `(("\\.org\\'" . ,directory))))
            (should (equal (helheim-make-hashed-backup-file-name-a
                            #'make-backup-file-name-1 file)
                           file)))
          ;; No rule: the name Emacs chose is kept.
          (let ((backup-directory-alist nil))
            (should (equal (helheim-make-hashed-backup-file-name-a
                            #'make-backup-file-name-1 file)
                           file))))
      (delete-directory directory t))))

;;; Posframe position

(ert-deftest helheim-core-posframe-padding ()
  "On a text terminal the padding is one cell, not twenty."
  (let ((info '( :parent-window-left 0 :parent-window-top 0
                 :parent-window-width 100 :parent-window-height 50
                 :posframe-width 30 :posframe-height 10
                 :mode-line-height 1))
        (helheim-posframe-padding 20))
    ;; Batch Emacs has no graphical display.
    (should-not (display-graphic-p))
    (should (equal (+posframe-poshandler-window-bottom-right-corner-with-padding
                    info)
                   '(69 . 38)))
    (cl-letf (((symbol-function 'display-graphic-p) (lambda (&rest _) t)))
      (should (equal (+posframe-poshandler-window-bottom-right-corner-with-padding
                      info)
                     '(50 . 19))))
    (let ((helheim-posframe-padding 0))
      (should (equal (+posframe-poshandler-window-bottom-right-corner-with-padding
                      info)
                     '(70 . 39))))))

;;; File names

(ert-deftest helheim-core-no-file-shadows-an-emacs-library ()
  "No file under user-lisp/ is named like a library that Emacs ships.
All those directories are on the `load-path', ahead of Emacs's own, so
such a file would be loaded by (require \\='NAME) instead of the real one."
  (let* ((user-lisp (expand-file-name "user-lisp/" helheim-core-test--root))
         (emacs-dirs (cl-remove-if-not
                      (lambda (dir)
                        (string-prefix-p (expand-file-name lisp-directory)
                                         (expand-file-name dir)))
                      load-path))
         (shadowing
          (cl-remove-if-not
           (lambda (file)
             (locate-file (file-name-base file) emacs-dirs
                          (get-load-suffixes)))
           (directory-files-recursively user-lisp "\\`[^.].*\\.el\\'"))))
    (should emacs-dirs)
    (should-not shadowing)))

(ert-deftest helheim-core-keybindings-lib-is-loadable ()
  "The renamed library provides its feature and defines its commands."
  (require 'helheim-keybindings-lib)
  (should (commandp 'helheim-keyboard-quit)))

;; A helper file that ended with (provide 'helheim-NAME '(lib)) made the
;; module feature itself present as soon as one helper was autoloaded, so a
;; later (require 'helheim-NAME) did nothing and the module never loaded.
(ert-deftest helheim-core-files-provide-only-their-own-feature ()
  "Every file under user-lisp/helheim/ provides the feature named like it."
  (let (wrong)
    (dolist (file (directory-files-recursively
                   (helheim-core-test--file "") "\\`[^.].*\\.el\\'"))
      (with-temp-buffer
        (insert-file-contents file)
        (while (re-search-forward "^(provide '\\([^ )\n]+\\)\\(.*\\)$" nil t)
          (unless (and (equal (match-string 1) (file-name-base file))
                       (equal (match-string 2) ")"))
            (push (cons (file-name-nondirectory file) (match-string 0))
                  wrong)))))
    (should-not wrong)))

(ert-deftest helheim-core-loading-a-lib-does-not-provide-its-module ()
  "Loading helper files leaves their modules still to be required."
  (dolist (module '(helheim-dired helheim-ibuffer helheim-edit-indirect))
    (let ((lib (intern (format "%s-lib" module))))
      (should-not (featurep module))
      (require lib)
      (should (featurep lib))
      (should-not (featurep module)))))

(provide 'helheim-core-test)
;;; helheim-core-test.el ends here
