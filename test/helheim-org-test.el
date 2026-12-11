;;; helheim-org-test.el --- Tests for helheim-org -*- lexical-binding: t; -*-
;;; Commentary:
;;
;; Run from the repository root:
;;
;;   bash test/run-ert.sh helheim-org-test
;;
;;; Code:

(require 'ert)
(require 'cl-lib)
(require 'hel)
(require 'which-key)
(require 'helheim-setup)

(defvar helheim-package-manager)
(defvar helheim-id-format "%Y%m%dT%H%M%S") ; defined by helheim-core
(defvar org-agenda-mode-map)
(defvar org-agenda-files)
(defvar org-agenda-window-setup)
(defvar org-agenda-sticky)
(defvar transient--prefix)
(declare-function transient-setup "transient")
(declare-function transient--emergency-exit "transient")
(declare-function org-agenda-list "org-agenda")
(defvar org-attach-commands)
(defvar org-attach-expert)
(defvar org-font-lock-extra-keywords)
(defvar org-image-actual-width)
(defvar org-modules)
(defvar helheim-org-insert-map)
(defvar helheim-org-image-width-fraction)
(defvar helheim-org-todo-keyword-symbols)
(defvar helheim-org-block-symbols)
(defvar helheim-org--padding-warned)
(declare-function helheim-org-attach "helheim-org-lib")
(declare-function helheim-org--url-or-nil "helheim-org-lib")
(declare-function helheim-org--heading-keyword-index "helheim-org-lib")
(declare-function helheim-org--add-padding-to-headings "helheim-org-lib")
(declare-function helheim-org-image-width "helheim-org")
(declare-function helheim-org--set-image-width "helheim-org")
(declare-function helheim-org-prettify-todo-keywords "helheim-org")
(declare-function helheim-org-prettify-blocks "helheim-org")

;; The module must load in an Emacs where the init file has set neither
;; `org-modules' nor `org-directory'.
(let ((helheim-package-manager nil))
  (require 'helheim-org))
(require 'org)
(require 'org-agenda)

(ert-deftest helheim-org-test-casual-agenda-menu-opens ()
  "\\`?' in the agenda opens Casual's menu.
Transient refuses a menu with an undefined suffix, and Org's development
branch does not autoload `org-info-find-node', one of them."
  (skip-unless (and (locate-library "casual-agenda")
                    (locate-library "transient")))
  (require 'transient)
  (require 'casual-agenda)
  (should (commandp 'org-info-find-node))
  (let ((org-agenda-files nil)
        (org-agenda-window-setup 'current-window)
        (org-agenda-sticky nil))
    (save-window-excursion
      (org-agenda-list)
      (unwind-protect
          (progn
            (should (derived-mode-p 'org-agenda-mode))
            (transient-setup 'casual-agenda-tmenu)
            (should (eq (eieio-oref transient--prefix 'command)
                        'casual-agenda-tmenu)))
        (transient--emergency-exit)
        (when (derived-mode-p 'org-agenda-mode)
          (kill-buffer))))))

(ert-deftest helheim-org-test-loads-without-org-variables ()
  "Loading the module adds org-attach without the init file's help."
  (should (memq 'org-attach org-modules))
  (should (featurep 'org-attach))
  (should (stringp org-directory)))

;;; Keys

(ert-deftest helheim-org-test-toggle-keys ()
  "Links and LaTeX previews each have a key under the toggle prefix."
  (should (eq (keymap-lookup org-mode-map "C-c t l")
              'org-toggle-link-display))
  (should (eq (keymap-lookup org-mode-map "C-c t M")
              'org-latex-preview)))

(ert-deftest helheim-org-test-insert-map-tags ()
  (should (eq (keymap-lookup helheim-org-insert-map "Q")
              'org-set-tags-command)))

(ert-deftest helheim-org-test-agenda-keys ()
  "Schedule and save do not share a key; `?' works without Casual."
  (should (eq (keymap-lookup org-agenda-mode-map "s") 'org-agenda-schedule))
  (should (eq (keymap-lookup org-agenda-mode-map "S")
              'org-save-all-org-buffers))
  (cl-letf (((symbol-function 'casual-agenda-tmenu) nil))
    (should (eq (keymap-lookup org-agenda-mode-map "?")
                'org-agenda-show-the-flagging-note)))
  (cl-letf (((symbol-function 'casual-agenda-tmenu) #'ignore))
    (should (eq (keymap-lookup org-agenda-mode-map "?")
                'casual-agenda-tmenu))))

;;; Attachments

(ert-deftest helheim-org-test-attach-heading-without-id ()
  "The attach menu opens on a heading that has no ID yet."
  (let ((org-attach-expert nil)
        text)
    (save-window-excursion
      (with-temp-buffer
        (org-mode)
        (insert "* a heading\n")
        (cl-letf (((symbol-function 'read-char-exclusive)
                   (lambda (&rest _)
                     (setq text (with-current-buffer "*Org Attach*"
                                  (buffer-string)))
                     ?q))
                  ((symbol-function 'org-fit-window-to-buffer) #'ignore)
                  ((symbol-function 'message) #'ignore))
          (helheim-org-attach))))
    (should (string-match-p "None yet" text))
    (should (string-match-p "Select an Attachment Command" text))
    (should-not (get-buffer "*Org Attach*"))))

;;; Links

(ert-deftest helheim-org-test-url-or-nil ()
  (should (equal (helheim-org--url-or-nil "https://example.org/a?b=1")
                 "https://example.org/a?b=1"))
  (should (equal (helheim-org--url-or-nil "  http://example.org\n")
                 "http://example.org"))
  ;; Text of which one line happens to start with "http".
  (should-not (helheim-org--url-or-nil "foo\nhttpd.conf"))
  (should-not (helheim-org--url-or-nil "see\nhttps://example.org for more"))
  (should-not (helheim-org--url-or-nil "httpd.conf"))
  (should-not (helheim-org--url-or-nil "")))

;;; Images

(ert-deftest helheim-org-test-image-width ()
  "The width is worked out per buffer, and only on a graphical frame."
  (cl-letf (((symbol-function 'display-graphic-p) (lambda (&rest _) t))
            ((symbol-function 'default-font-width) (lambda (&rest _) 10)))
    (with-temp-buffer
      (setq-local fill-column 80)
      (let ((helheim-org-image-width-fraction 0.5))
        (should (= (helheim-org-image-width) 400)))
      (let ((helheim-org-image-width-fraction nil))
        (should-not (helheim-org-image-width)))
      ;; Only Org buffers get the local value.
      (helheim-org--set-image-width)
      (should-not (local-variable-p 'org-image-actual-width))
      (delay-mode-hooks (org-mode))
      (setq-local fill-column 80)
      (let ((helheim-org-image-width-fraction 0.5))
        (helheim-org--set-image-width))
      (should (equal org-image-actual-width '(400)))))
  (cl-letf (((symbol-function 'display-graphic-p) (lambda (&rest _) nil)))
    (with-temp-buffer
      (delay-mode-hooks (org-mode))
      (helheim-org--set-image-width)
      (should-not (local-variable-p 'org-image-actual-width)))))

(ert-deftest helheim-org-test-image-width-not-frozen-at-load ()
  "Loading the module does not put a pixel width into the default."
  (should (eq (default-value 'org-image-actual-width)
              (eval (car (get 'org-image-actual-width 'standard-value)) t)))
  (should (advice-member-p #'helheim-org--set-image-width
                           'org-link-preview-region)))

;;; Prettify symbols

(ert-deftest helheim-org-test-prettify-reads-the-options ()
  (with-temp-buffer
    (let ((helheim-org-todo-keyword-symbols '(("TODO" . ?T)))
          (helheim-org-block-symbols '(("#+begin_src" . ?S))))
      (helheim-org-prettify-todo-keywords)
      (helheim-org-prettify-blocks)
      (should (equal prettify-symbols-alist
                     '(("TODO" . ?T)
                       ("#+begin_src" . ?S)
                       ("#+BEGIN_SRC" . ?S))))))
  (with-temp-buffer
    (let ((helheim-org-todo-keyword-symbols nil)
          (helheim-org-block-symbols nil))
      (helheim-org-prettify-todo-keywords)
      (helheim-org-prettify-blocks)
      (should-not prettify-symbols-alist))))

(ert-deftest helheim-org-test-default-glyphs-cover-default-keywords ()
  "Every keyword the module sets has a glyph."
  (dolist (sequence org-todo-keywords)
    (dolist (keyword (cdr sequence))
      (unless (equal keyword "|")
        (should (assoc keyword helheim-org-todo-keyword-symbols))))))

;;; Heading padding

(ert-deftest helheim-org-test-heading-padding-finds-the-rule ()
  "The heading rule is found by its shape, wherever it is in the list."
  (let ((rule '("^\\(\\**\\)\\(\\* \\)\\(.*\\)"
                (1 (org-get-level-face 1))
                (2 (org-get-level-face 2))
                (3 (org-get-level-face 3)))))
    (should (= 2 (helheim-org--heading-keyword-index
                  `(("a" (0 'bold)) (some-function) ,rule ("b" . 'italic)))))
    (should-not (helheim-org--heading-keyword-index
                 '(("a" (0 'bold)) (some-function))))))

(ert-deftest helheim-org-test-heading-padding-real-keywords ()
  "Org's own keyword list has a rule that the padding code recognizes."
  (with-temp-buffer
    (let ((org-font-lock-set-keywords-hook
           (list (lambda ()
                   (should (helheim-org--heading-keyword-index
                            org-font-lock-extra-keywords))))))
      (delay-mode-hooks (org-mode))
      (insert "* heading\n")
      (font-lock-ensure))))

(ert-deftest helheim-org-test-heading-padding-missing-rule ()
  "Without the heading rule nothing is replaced and one warning is shown."
  (let ((org-font-lock-extra-keywords (list '("a" (0 'bold)) '("b" (0 'bold))))
        (helheim-org--padding-warned nil)
        (warnings 0))
    (cl-letf (((symbol-function 'display-warning)
               (lambda (&rest _) (cl-incf warnings))))
      (helheim-org--add-padding-to-headings)
      (helheim-org--add-padding-to-headings))
    (should (= warnings 1))
    (should (equal org-font-lock-extra-keywords
                   '(("a" (0 'bold)) ("b" (0 'bold)))))))

;;; helheim-org-node: the generated agenda file list

(defvar helheim-org-node-manage-agenda-files)
(defvar helheim-org-node-extra-agenda-files)
(defvar helheim-org-node-inactive-todo-states)
(defvar org-mem-watch-dirs)
(defvar +display-buffer-based-on-window-count nil)
(declare-function helheim-org-node-done-keywords "helheim-org-node-lib")
(declare-function helheim-org-node-open-todo-state-p "helheim-org-node-lib")
(declare-function helheim-org-node-set-agenda-files "helheim-org-node-lib")
(declare-function helheim-org-node-backlinks-buffer "helheim-org-node-lib")
(declare-function helheim-org-mem-agenda-entry-default-p "helheim-org-node-lib")
(declare-function helheim-org-mem-agenda-ignored-file-default-p
                  "helheim-org-node-lib")

(let ((helheim-package-manager nil))
  (require 'helheim-org-node))
(require 'org-mem)
(load "helheim-org-node-lib" nil t)

(declare-function helheim-org-node-ensure-org-directory "helheim-org-node")

(ert-deftest helheim-org-node-creates-a-missing-org-directory ()
  "org-mem signals an error for a watched directory that does not exist."
  (let* ((parent (make-temp-file "helheim-org-test" t))
         (notes (expand-file-name "notes/" parent))
         (other (expand-file-name "other/" parent)))
    (unwind-protect
        (progn
          ;; Not watched: left alone.
          (let ((org-directory notes)
                (org-mem-watch-dirs (list other)))
            (helheim-org-node-ensure-org-directory)
            (should-not (file-exists-p notes))
            (should-not (file-exists-p other)))
          ;; Watched, also when spelled without the final slash.
          (let ((org-directory notes)
                (org-mem-watch-dirs (list other (directory-file-name notes))))
            (helheim-org-node-ensure-org-directory)
            (should (file-directory-p notes))
            (should-not (file-exists-p other))
            ;; A second call is harmless.
            (helheim-org-node-ensure-org-directory)))
      (delete-directory parent t))))

(cl-defun helheim-org-test--entry (&key todo closed scheduled deadline active)
  "Return an org-mem entry with the TODO state and the given time stamps.
CLOSED, SCHEDULED, DEADLINE and ACTIVE are non-nil to have one."
  (let ((time 1765411200))
    (make-org-mem-entry :todo-state todo
                        :closed-int (and closed time)
                        :scheduled-int (and scheduled time)
                        :deadline-int (and deadline time)
                        :active-timestamps-int (and active (list time)))))

(defmacro helheim-org-test--with-entries (files &rest body)
  "Run BODY with org-mem stubbed to know FILES.
FILES is an alist of (FILE . ENTRIES); make an entry with
`helheim-org-test--entry'."
  (declare (indent 1))
  `(let ((files ,files))
     (cl-letf (((symbol-function 'org-mem-all-files)
                (lambda () (mapcar #'car files)))
               ((symbol-function 'org-mem-entries-in)
                (lambda (file) (cdr (assoc file files))))
               ((symbol-function 'org-mem-file-keywords)
                (lambda (file)
                  (and (string-match-p "ignored" file)
                       '(("CATEGORY" "ignore"))))))
       ,@body)))

(ert-deftest helheim-org-test-done-keywords ()
  (let ((org-todo-keywords '((sequence "MAYBE" "TODO(t)" "|" "DONE(d!)"
                                       "CANCELLED(c@/!)")
                             (sequence "READ" "NEXT" "|" "DONE")
                             (sequence "OPEN" "CLOSED"))))
    (should (equal (helheim-org-node-done-keywords)
                   '("DONE" "CANCELLED" "CLOSED")))))

(ert-deftest helheim-org-test-open-todo-state ()
  (let ((org-todo-keywords '((sequence "MAYBE" "TODO" "NEXT" "WAIT" "|"
                                       "DONE" "CANCELLED")))
        (helheim-org-node-inactive-todo-states '("MAYBE")))
    (should (helheim-org-node-open-todo-state-p "TODO"))
    (should (helheim-org-node-open-todo-state-p "WAIT"))
    (should-not (helheim-org-node-open-todo-state-p "MAYBE"))
    (should-not (helheim-org-node-open-todo-state-p "DONE"))
    ;; A cancelled task is done even without a CLOSED time stamp.
    (should-not (helheim-org-node-open-todo-state-p "CANCELLED"))
    (should-not (helheim-org-node-open-todo-state-p nil))))

(ert-deftest helheim-org-test-agenda-entry-predicate ()
  (let ((org-todo-keywords '((sequence "TODO" "|" "DONE" "CANCELLED")))
        (helheim-org-node-inactive-todo-states '("MAYBE")))
    (helheim-org-test--with-entries nil
      (should (helheim-org-mem-agenda-entry-default-p (helheim-org-test--entry :todo "TODO")))
      (should (helheim-org-mem-agenda-entry-default-p (helheim-org-test--entry :scheduled t)))
      (should (helheim-org-mem-agenda-entry-default-p (helheim-org-test--entry :deadline t)))
      (should (helheim-org-mem-agenda-entry-default-p
               (helheim-org-test--entry :todo "DONE" :closed t :active t)))
      (should-not (helheim-org-mem-agenda-entry-default-p (helheim-org-test--entry :todo "CANCELLED")))
      (should-not (helheim-org-mem-agenda-entry-default-p (helheim-org-test--entry :todo "MAYBE")))
      (should-not (helheim-org-mem-agenda-entry-default-p
                   (helheim-org-test--entry :todo "TODO" :closed t)))
      (should-not (helheim-org-mem-agenda-entry-default-p (helheim-org-test--entry))))))

(ert-deftest helheim-org-test-agenda-ignored-file ()
  "Only the part of the path below the watched directory is tested."
  (helheim-org-test--with-entries nil
    (let ((org-mem-watch-dirs '("/home/archivist/notes/")))
      (should-not (helheim-org-mem-agenda-ignored-file-default-p
                   "/home/archivist/notes/todo.org"))
      (should (helheim-org-mem-agenda-ignored-file-default-p
               "/home/archivist/notes/archive/2025.org"))
      (should (helheim-org-mem-agenda-ignored-file-default-p
               "/home/archivist/notes/todo.org_archive"))
      (should (helheim-org-mem-agenda-ignored-file-default-p
               "/home/archivist/notes/ignored.org"))
      ;; A file outside every watched directory: its name alone counts.
      (should-not (helheim-org-mem-agenda-ignored-file-default-p
                   "/srv/archive/todo.org")))))

(ert-deftest helheim-org-test-set-agenda-files ()
  (let ((org-todo-keywords '((sequence "TODO" "|" "DONE")))
        (org-mem-watch-dirs '("/n/"))
        (org-agenda-files '("/mine.org"))
        (helheim-org-node-inactive-todo-states nil)
        (helheim-org-node-extra-agenda-files '("/elsewhere/work.org"))
        (helheim-org-node-manage-agenda-files t))
    (helheim-org-test--with-entries
        `(("/n/a.org" ,(helheim-org-test--entry :todo "TODO"))
          ("/n/b.org" ,(helheim-org-test--entry :todo "DONE"))
          ("/n/archive/c.org" ,(helheim-org-test--entry :todo "TODO")))
      (helheim-org-node-set-agenda-files)
      (should (equal org-agenda-files '("/n/a.org" "/elsewhere/work.org")))
      ;; Switched off: the list is the user's.
      (setq org-agenda-files '("/mine.org")
            helheim-org-node-manage-agenda-files nil)
      (helheim-org-node-set-agenda-files)
      (should (equal org-agenda-files '("/mine.org"))))))

(ert-deftest helheim-org-test-node-old-names-still-work ()
  (should (eq (indirect-function 'helheim-set-agenda-files)
              (indirect-function 'helheim-org-node-set-agenda-files)))
  (should (eq (indirect-function 'helheimg-org-node-create-ignored-node)
              (indirect-function 'helheim-org-node-create-ignored-node))))

(ert-deftest helheim-org-test-backlinks-need-a-node ()
  "The backlinks command says why it cannot show anything."
  (with-temp-buffer
    (should (equal (cadr (should-error (helheim-org-node-backlinks-buffer)
                                       :type 'user-error))
                   "Not in an Org buffer")))
  (with-temp-buffer
    (delay-mode-hooks (org-mode))
    (insert "* no id here\n")
    (should (string-match-p
             "No node at point"
             (cadr (should-error (helheim-org-node-backlinks-buffer)
                                 :type 'user-error))))))

(provide 'helheim-org-test)
;;; helheim-org-test.el ends here
