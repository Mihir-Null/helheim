;;; helheim-org-reading-test.el --- Tests for helheim-org-reading-lib -*- lexical-binding: t -*-
;;; Commentary:
;;
;; Run from the repository root:
;;
;;   emacs -Q --batch -L user-lisp/helheim/org-mode/helheim-org-reading \
;;         -l test/helheim-org-reading-test.el -f ert-run-tests-batch-and-exit
;;
;;; Code:

(require 'ert)
(require 'cl-lib)
(require 'helheim-org-reading-lib)

(defvar helheim-org-reading-watch-dirs nil)
(defvar helheim-org-reading--merged-dirs)
(defvar org-mem-watch-dirs nil)
(defvar org-mem-exclude '("/node_modules/" "/backup"))
(defvar org-noter-get-buffer-file-name-hook)

;; `helheim-org-reading-register-dir' only acts when org-mem is in use.
(unless (featurep 'org-mem) (provide 'org-mem))
(defvar org-noter-property-doc-file "NOTER_DOCUMENT")
(defvar org-noter-headline-title-decoration "")

(defconst helheim-org-reading-test--module-file
  (expand-file-name
   "../user-lisp/helheim/org-mode/helheim-org-reading/helheim-org-reading.el"
   (file-name-directory (or load-file-name buffer-file-name)))
  "The module file; it needs `setup' and cannot be loaded here.")

(defun helheim-org-reading-test--eval-defcustom ()
  "Evaluate the real `helheim-org-reading-watch-dirs' defcustom."
  (with-temp-buffer
    (insert-file-contents helheim-org-reading-test--module-file)
    (re-search-forward "^(defcustom helheim-org-reading-watch-dirs ")
    (goto-char (match-beginning 0))
    (eval (read (current-buffer)) t)))

(defmacro helheim-org-reading-test--with-temp-dir (var &rest body)
  "Bind VAR to a fresh temporary directory while running BODY."
  (declare (indent 1))
  `(let ((,var (file-name-as-directory (make-temp-file "hor-test" t))))
     (unwind-protect (progn ,@body)
       (delete-directory ,var t))))

(defmacro helheim-org-reading-test--with-stubbed-customize (&rest body)
  "Run BODY with `customize-save-variable' setting the value only.
Also isolate `org-id-locations-file' from the user's."
  `(let ((helheim-org-reading-watch-dirs nil)
         (helheim-org-reading--merged-dirs nil)
         (org-mem-watch-dirs nil)
         (org-id-locations-file (make-temp-file "hor-ids"))
         (org-id-track-globally nil))
     (cl-letf (((symbol-function 'customize-save-variable)
                (lambda (symbol value &rest _)
                  (set symbol value)
                  (helheim-org-reading-sync-watch-dirs)))
               ((symbol-function 'y-or-n-p) (lambda (&rest _) t))
               ((symbol-function 'message) #'ignore))
       ,@body)))

;;; Watched directories

(ert-deftest helheim-org-reading-test-dir-covered ()
  (should (helheim-org-reading-dir-covered-p "/a/b/" '("/a/b")))
  (should (helheim-org-reading-dir-covered-p "/a/b/c" '("/x" "/a/b/")))
  (should-not (helheim-org-reading-dir-covered-p "/a/bc/" '("/a/b/")))
  (should-not (helheim-org-reading-dir-covered-p "/a/" '("/a/b/")))
  (should-not (helheim-org-reading-dir-covered-p "/a/" nil))
  ;; Directories that org-mem skips even below a watched directory.
  (should-not (helheim-org-reading-dir-covered-p "/a/b/_papers/" '("/a/b/")))
  (should-not (helheim-org-reading-dir-covered-p "/a/b/.hidden/x/" '("/a/b/")))
  (should-not (helheim-org-reading-dir-covered-p "/a/b/backups/" '("/a/b/")))
  (should (helheim-org-reading-dir-covered-p "/a/b/my_papers/" '("/a/b/"))))

(ert-deftest helheim-org-reading-test-dir-covered-symlink ()
  (helheim-org-reading-test--with-temp-dir dir
    (let ((watched (expand-file-name "notes/" dir))
          (target (expand-file-name "elsewhere/" dir)))
      (make-directory watched)
      (make-directory target)
      (make-symbolic-link (directory-file-name target)
                          (expand-file-name "link" watched))
      (should (helheim-org-reading-dir-covered-p watched (list watched)))
      ;; org-mem does not follow symlinked subdirectories.
      (should-not (helheim-org-reading-dir-covered-p
                   (expand-file-name "link/" watched) (list watched))))))

(ert-deftest helheim-org-reading-test-register-excluded-dir ()
  (helheim-org-reading-test--with-stubbed-customize
   (cl-letf (((symbol-function 'y-or-n-p)
              (lambda (&rest _) (error "Should not ask"))))
     (setq org-mem-watch-dirs (list "/notes/"))
     (helheim-org-reading-register-dir "/notes/_papers/")
     (should-not helheim-org-reading-watch-dirs))))

(ert-deftest helheim-org-reading-test-merge-watch-dirs ()
  (should (equal (helheim-org-reading-merge-watch-dirs
                  '("/notes/") '("/papers/" "/notes/sub/" "/papers/x/"))
                 '("/notes/" "/papers/")))
  (should (equal (helheim-org-reading-merge-watch-dirs nil '("/a/"))
                 '("/a/")))
  ;; WATCHED itself is not modified.
  (let ((watched (list "/notes/")))
    (helheim-org-reading-merge-watch-dirs watched '("/papers/"))
    (should (equal watched '("/notes/")))))

(ert-deftest helheim-org-reading-test-sync-watch-dirs ()
  (let ((helheim-org-reading-watch-dirs '("/papers/" "/notes/sub/"))
        (helheim-org-reading--merged-dirs nil)
        (org-mem-watch-dirs '("/notes/")))
    (should (helheim-org-reading-sync-watch-dirs))
    (should (equal org-mem-watch-dirs '("/notes/" "/papers/")))
    ;; Idempotent.
    (should-not (helheim-org-reading-sync-watch-dirs))
    (should (equal org-mem-watch-dirs '("/notes/" "/papers/")))
    ;; Removing an entry removes it from `org-mem-watch-dirs' too, but
    ;; never the user's own entries.
    (setq helheim-org-reading-watch-dirs '("/notes/"))
    (should (helheim-org-reading-sync-watch-dirs))
    (should (equal org-mem-watch-dirs '("/notes/")))))

(ert-deftest helheim-org-reading-test-register-dir ()
  (helheim-org-reading-test--with-stubbed-customize
   (setq org-mem-watch-dirs (list "/notes/"))
   (helheim-org-reading-register-dir "/notes/papers/")
   (should-not helheim-org-reading-watch-dirs)
   (helheim-org-reading-register-dir "/papers/")
   (should (equal helheim-org-reading-watch-dirs '("/papers/")))
   (should (equal org-mem-watch-dirs '("/notes/" "/papers/")))
   ;; A second registration changes nothing.
   (helheim-org-reading-register-dir "/papers")
   (should (equal helheim-org-reading-watch-dirs '("/papers/")))
   ;; Nor does one before org-mem has merged the saved directories.
   (setq org-mem-watch-dirs (list "/notes/"))
   (helheim-org-reading-register-dir "/papers/sub/")
   (should (equal helheim-org-reading-watch-dirs '("/papers/")))))

(ert-deftest helheim-org-reading-test-register-dir-save-fails ()
  (helheim-org-reading-test--with-temp-dir dir
    (helheim-org-reading-test--with-stubbed-customize
     (cl-letf (((symbol-function 'customize-save-variable)
                (lambda (symbol value &rest _)
                  (set symbol value)
                  (error "Cannot write custom-file"))))
       (let ((pdf (expand-file-name "paper.pdf" dir))
             (org-noter-get-buffer-file-name-hook nil)
             ;; ERT sets it; `with-demoted-errors' then re-signals.
             (debug-on-error nil))
         ;; The notes file is still created; no error reaches org-noter.
         (should-not (helheim-org-reading-noter-prepare-notes nil pdf))
         (should (file-exists-p (expand-file-name "paper-notes.org" dir)))
         (should (equal helheim-org-reading-watch-dirs
                        (list (abbreviate-file-name dir))))
         (when-let* ((buf (get-file-buffer
                           (expand-file-name "paper-notes.org" dir))))
           (kill-buffer buf)))))))

(ert-deftest helheim-org-reading-test-register-dir-declined ()
  (helheim-org-reading-test--with-stubbed-customize
   (cl-letf (((symbol-function 'y-or-n-p) #'ignore))
     (helheim-org-reading-register-dir "/papers/")
     (should-not helheim-org-reading-watch-dirs)
     (should-not org-mem-watch-dirs))))

(ert-deftest helheim-org-reading-test-register-dir-without-org-mem ()
  (helheim-org-reading-test--with-stubbed-customize
   (cl-letf (((symbol-function 'helheim-org-reading--org-mem-in-use-p) #'ignore)
             ((symbol-function 'y-or-n-p)
              (lambda (&rest _) (error "Should not ask"))))
     (helheim-org-reading-register-dir "/papers/")
     (should-not helheim-org-reading-watch-dirs))))

;; The real option: saved with Customize, its `:set' updates org-mem.
(ert-deftest helheim-org-reading-test-saved-option ()
  (helheim-org-reading-test--eval-defcustom)
  (let* ((custom-file (make-temp-file "hor-custom" nil ".el"))
         ;; Under -Q, Customize refuses to save without an init file.
         (user-init-file custom-file)
         (helheim-org-reading-watch-dirs nil)
         (helheim-org-reading--merged-dirs nil)
         (org-mem-watch-dirs (list "/notes/"))
         (resets 0))
    (cl-letf (((symbol-function 'org-mem-reset)
               (lambda (&rest _) (cl-incf resets)))
              ((symbol-function 'message) #'ignore))
      (unwind-protect
          (progn
            (customize-save-variable 'helheim-org-reading-watch-dirs
                                     '("/papers/"))
            (should (equal org-mem-watch-dirs '("/notes/" "/papers/")))
            (should (= resets 1))
            (with-temp-buffer
              (insert-file-contents custom-file)
              (should (string-match-p
                       "'(helheim-org-reading-watch-dirs '(\"/papers/\"))"
                       (buffer-string))))
            ;; Removing the entry stops indexing it without a restart.
            (customize-save-variable 'helheim-org-reading-watch-dirs nil)
            (should (equal org-mem-watch-dirs '("/notes/")))
            (should (= resets 2)))
        (delete-file custom-file)))))

;;; File nodes

(ert-deftest helheim-org-reading-test-ensure-file-node-empty ()
  (with-temp-buffer
    (org-mode)
    (let ((id (helheim-org-reading-ensure-file-node "Paper")))
      (should (stringp id))
      (should (equal (helheim-org-reading-file-id) id))
      (should (string-match-p "^#\\+title: Paper$" (buffer-string)))
      ;; Idempotent.
      (should (equal (helheim-org-reading-ensure-file-node "Other") id))
      (should-not (string-match-p "Other" (buffer-string))))))

(ert-deftest helheim-org-reading-test-ensure-file-node-keeps-content ()
  (with-temp-buffer
    (org-mode)
    (insert "* Heading\n:PROPERTIES:\n:ID: heading-id\n:END:\nBody\n")
    (let ((id (helheim-org-reading-ensure-file-node "Paper")))
      ;; A heading's ID is not a file-level ID.
      (should-not (equal id "heading-id"))
      (should (equal (helheim-org-reading-file-id) id))
      (should (string-match-p "\n\n\\* Heading\n" (buffer-string)))
      (goto-char (point-max))
      (re-search-backward "^\\* Heading")
      (should (equal (org-entry-get nil "ID") "heading-id")))))

;;; org-noter

(ert-deftest helheim-org-reading-test-noter-notes-file ()
  (should (equal (helheim-org-reading-noter-notes-file "/a/b/paper.pdf")
                 "/a/b/paper-notes.org"))
  (should (equal (helheim-org-reading-noter-notes-file "/a/b/v1.2.paper.djvu")
                 "/a/b/v1.2.paper-notes.org"))
  (should (equal (helheim-org-reading-noter-notes-name "/a/b/paper.pdf")
                 "paper-notes.org")))

(ert-deftest helheim-org-reading-test-noter-prepare-notes ()
  (helheim-org-reading-test--with-temp-dir dir
    (helheim-org-reading-test--with-stubbed-customize
     (let* ((pdf (expand-file-name "paper.pdf" dir))
            (notes (expand-file-name "paper-notes.org" dir))
            (org-noter-get-buffer-file-name-hook nil))
       ;; Returns nil so org-noter's default function still runs.
       (should-not (helheim-org-reading-noter-prepare-notes nil pdf))
       (should (file-exists-p notes))
       (with-temp-buffer
         (insert-file-contents notes)
         (org-mode)
         (should (helheim-org-reading-file-id))
         (should (string-match-p "^#\\+title: paper$" (buffer-string)))
         ;; The document heading org-noter looks for.
         (should (string-match-p "^\\* paper\n:PROPERTIES:\n:NOTER_DOCUMENT: paper.pdf\n"
                                 (buffer-string))))
       (should (equal helheim-org-reading-watch-dirs
                      (list (abbreviate-file-name dir))))
       ;; An existing notes file is left alone.
       (with-current-buffer (find-file-noselect notes)
         (goto-char (point-max))
         (insert "* mine\n")
         (save-buffer)
         (kill-buffer))
       (let ((before (with-temp-buffer
                       (insert-file-contents notes)
                       (buffer-string))))
         (should-not (helheim-org-reading-create-notes-file notes "paper"))
         (with-temp-buffer
           (insert-file-contents notes)
           (should (equal (buffer-string) before))))
       (when-let* ((buf (get-file-buffer notes))) (kill-buffer buf))))))

(ert-deftest helheim-org-reading-test-noter-existing-notes-become-node ()
  (helheim-org-reading-test--with-temp-dir dir
    (helheim-org-reading-test--with-stubbed-customize
     (let ((notes (expand-file-name "paper-notes.org" dir)))
       (with-temp-file notes (insert "* paper\nOld note\n"))
       (should-not (helheim-org-reading-create-notes-file notes "paper" "* x\n"))
       (with-temp-buffer
         (insert-file-contents notes)
         (org-mode)
         (should (helheim-org-reading-file-id))
         ;; Content kept, BODY not added.
         (should (string-match-p "\n\n\\* paper\nOld note\n\\'" (buffer-string)))
         (should-not (string-match-p "^\\* x$" (buffer-string))))
       (should (equal helheim-org-reading-watch-dirs
                      (list (abbreviate-file-name dir))))
       (when-let* ((buf (get-file-buffer notes))) (kill-buffer buf))))))

;; Regression: "paper.org" is often the Org source of "paper.pdf".
(ert-deftest helheim-org-reading-test-noter-keeps-org-source ()
  (helheim-org-reading-test--with-temp-dir dir
    (helheim-org-reading-test--with-stubbed-customize
     (let* ((pdf (expand-file-name "paper.pdf" dir))
            (source (expand-file-name "paper.org" dir))
            (notes (expand-file-name "paper-notes.org" dir))
            (org-noter-get-buffer-file-name-hook nil))
       (with-temp-file source (insert "#+title: My paper\n* Introduction\n"))
       (helheim-org-reading-noter-prepare-notes nil pdf)
       (with-temp-buffer
         (insert-file-contents source)
         (should (equal (buffer-string) "#+title: My paper\n* Introduction\n")))
       (should (file-exists-p notes))
       (when-let* ((buf (get-file-buffer notes))) (kill-buffer buf))))))

;;; org-remark

(ert-deftest helheim-org-reading-test-remark-advice ()
  (helheim-org-reading-test--with-temp-dir dir
    (helheim-org-reading-test--with-stubbed-customize
     (let ((source (find-file-noselect (expand-file-name "chapter.txt" dir)))
           (notes (find-file-noselect (expand-file-name "chapter-notes.org" dir)))
           (web (get-buffer-create " *hor-web*")))
       (unwind-protect
           (progn
             (with-current-buffer notes (org-mode))
             ;; A source that does not visit a file: nothing happens.
             (helheim-org-reading-remark-ensure-node-a nil web notes)
             (with-current-buffer notes
               (should-not (helheim-org-reading-file-id)))
             ;; A file source: the notes buffer becomes a node.
             (helheim-org-reading-remark-ensure-node-a nil source notes)
             (with-current-buffer notes
               (should (helheim-org-reading-file-id))
               (should (string-match-p
                        (format "^#\\+title: Margin notes: %s$"
                                (regexp-quote
                                 (file-name-nondirectory
                                  (directory-file-name dir))))
                        (buffer-string))))
             (should (equal helheim-org-reading-watch-dirs
                            (list (abbreviate-file-name dir)))))
         (dolist (buf (list source notes web))
           (with-current-buffer buf (set-buffer-modified-p nil))
           (kill-buffer buf)))))))

(provide 'helheim-org-reading-test)
;;; helheim-org-reading-test.el ends here
