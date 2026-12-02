;;; helheim-org-press-test.el    -*- lexical-binding: t; no-byte-compile: t -*-
;;; Commentary:
;;
;; Run from the repository root with:
;;
;;   emacs -Q --batch -L user-lisp/helheim/org-mode/helheim-org-press \
;;     -l user-lisp/helheim/org-mode/helheim-org-press/test/helheim-org-press-test.el \
;;     -f ert-run-tests-batch-and-exit
;;
;;; Code:

(require 'ert)
(load "helheim-org-press-lib" nil t)

(defmacro helheim-org-press-test--with-root (config &rest body)
  "Evaluate BODY with `root' bound to a temp project holding CONFIG.
CONFIG is a string written to the publishing config file, or nil for none.
`project-current' treats the temp directory as a transient project."
  (declare (indent 1))
  `(let* ((root (file-name-as-directory (make-temp-file "org-press-" t)))
          (project-find-functions (list (lambda (_dir) (cons 'transient root))))
          (org-publish-timestamp-directory
           (file-name-as-directory (expand-file-name ".timestamps" root)))
          (org-publish-project-alist nil))
     (unwind-protect
         (progn
           (when ,config
             (with-temp-file (expand-file-name helheim-org-press-config-file root)
               (insert ,config)))
           ,@body)
       (delete-directory root t))))

(defun helheim-org-press-test--qualified (name root)
  (helheim-org-press-qualify-name name root))

;;; Discovery

(ert-deftest helheim-org-press-test-root-requires-config ()
  (helheim-org-press-test--with-root nil
    (should-not (helheim-org-press-root root)))
  (helheim-org-press-test--with-root "((\"a\" :base-directory \".\"))"
    (should (equal (helheim-org-press-root root) root))))

;;; Reading

(ert-deftest helheim-org-press-test-resolves-dirs-and-names ()
  (helheim-org-press-test--with-root
      ";; comment\n((\"notes\" :base-directory \"src\" :publishing-directory \"out\")
 (\"site\" :components (\"notes\" \"global-thing\")))\n;; trailing comment\n"
    (let* ((specs (helheim-org-press-read-config root))
           (notes (assoc (helheim-org-press-test--qualified "notes" root) specs))
           (site (assoc (helheim-org-press-test--qualified "site" root) specs)))
      (should notes)
      (should (equal (plist-get (cdr notes) :base-directory)
                     (expand-file-name "src/" root)))
      (should (equal (plist-get (cdr notes) :publishing-directory)
                     (expand-file-name "out/" root)))
      ;; Local component names are qualified; unknown ones are left alone so
      ;; they can refer to projects in the global alist.
      (should (equal (plist-get (cdr site) :components)
                     (list (helheim-org-press-test--qualified "notes" root)
                           "global-thing"))))))

(ert-deftest helheim-org-press-test-absolute-dirs-kept ()
  (helheim-org-press-test--with-root
      "((\"a\" :base-directory \"/srv/notes/\" :publishing-directory \"~/www\"))"
    (let ((plist (cdar (helheim-org-press-read-config root))))
      (should (equal (plist-get plist :base-directory) "/srv/notes/"))
      (should (equal (plist-get plist :publishing-directory)
                     (file-name-as-directory (expand-file-name "~/www")))))))

(ert-deftest helheim-org-press-test-leading-quote-accepted ()
  (helheim-org-press-test--with-root "'((\"a\" :base-directory \".\"))"
    (should (= 1 (length (helheim-org-press-read-config root))))))

(ert-deftest helheim-org-press-test-symbol-functions-allowed ()
  (helheim-org-press-test--with-root
      "((\"a\" :base-directory \".\" :publishing-function (org-html-publish-to-html org-org-publish-to-org)))"
    (should (equal (plist-get (cdar (helheim-org-press-read-config root))
                              :publishing-function)
                   '(org-html-publish-to-html org-org-publish-to-org)))))

;;; Rejection: the file is data and must never smuggle in code

(ert-deftest helheim-org-press-test-rejects-code ()
  (dolist (config '("((\"a\" :preparation-function (lambda (_) (delete-file \"x\"))))"
                    "((\"a\" :html-preamble #'(lambda (_) \"x\")))"
                    "((\"a\" :x (1 . (closure (t) () 1))))"
                    "((\"a\" :x [1 2]))"))
    (helheim-org-press-test--with-root config
      (should-error (helheim-org-press-read-config root) :type 'user-error))))

(ert-deftest helheim-org-press-test-rejects-malformed ()
  (dolist (config '(""                              ; empty
                    "(("                            ; unbalanced
                    "()"                            ; no specs
                    "((a :base-directory \".\"))"   ; name not a string
                    "((\"a\" :base-directory))"     ; odd plist
                    "((\"a\" base-directory \".\"))" ; key not a keyword
                    "((\"a\")) ((\"b\"))"))         ; two lists
    (helheim-org-press-test--with-root config
      (should-error (helheim-org-press-read-config root) :type 'user-error))))

(ert-deftest helheim-org-press-test-config-is-not-evaluated ()
  (let ((sentinel (make-symbol "unset")))
    (defvar helheim-org-press-test--side-effect nil)
    (setq helheim-org-press-test--side-effect sentinel)
    (helheim-org-press-test--with-root
        "((\"a\" :base-directory (setq helheim-org-press-test--side-effect 1)))"
      (ignore-errors (helheim-org-press-read-config root))
      (should (eq helheim-org-press-test--side-effect sentinel)))))

;;; Global alist is untouched and still visible

(ert-deftest helheim-org-press-test-global-alist-preserved ()
  (helheim-org-press-test--with-root "((\"a\" :base-directory \".\"))"
    (let* ((global '(("global" :base-directory "/tmp/")))
           (org-publish-project-alist global)
           (inside (helheim-org-press-with-project root
                     (copy-sequence org-publish-project-alist))))
      (should (equal (mapcar #'car inside)
                     (list (helheim-org-press-test--qualified "a" root) "global")))
      (should (eq org-publish-project-alist global)))))

;;; Output paths for preview

(ert-deftest helheim-org-press-test-html-output-file ()
  (let ((project '("p" :base-directory "/n/" :publishing-directory "/w/"
                   :publishing-function org-html-publish-to-html)))
    (should (equal (helheim-org-press-html-output-file "/n/a/b.org" project)
                   "/w/a/b.html")))
  (let ((project '("p" :base-directory "/n/" :publishing-directory "/w/"
                   :publishing-function org-latex-publish-to-pdf)))
    (should-not (helheim-org-press-html-output-file "/n/a.org" project))))

;;; End to end: publish a small project with native org-publish

(ert-deftest helheim-org-press-test-publish-end-to-end ()
  (helheim-org-press-test--with-root
      "((\"notes\" :base-directory \"notes\" :publishing-directory \"public\"
          :publishing-function org-html-publish-to-html :recursive t
          :with-toc nil :section-numbers nil))"
    (make-directory (expand-file-name "notes/sub" root) t)
    (with-temp-file (expand-file-name "notes/a.org" root)
      (insert "#+title: A\n\nSee [[id:b-node][B]]. Math: \\(x^2\\)\n"))
    (with-temp-file (expand-file-name "notes/sub/b.org" root)
      (insert "#+title: B\n* Heading\n:PROPERTIES:\n:ID: b-node\n:END:\nText\n"))
    (let ((org-id-locations (make-hash-table :test 'equal))
          (org-id-locations-file (expand-file-name ".ids" root))
          (org-id-track-globally t)
          (default-directory root))
      (puthash "b-node" (expand-file-name "notes/sub/b.org" root) org-id-locations)
      (let ((inhibit-message t))
        (helheim-org-press-publish-all))
      (let ((a (expand-file-name "public/a.html" root))
            (b (expand-file-name "public/sub/b.html" root)))
        (should (file-exists-p a))
        (should (file-exists-p b))
        (with-temp-buffer
          (insert-file-contents a)
          ;; id: link resolved to the published file of its target
          (should (search-forward "sub/b.html#" nil t))
          ;; math kept for MathJax
          (goto-char (point-min))
          (should (search-forward "\\(x^2\\)" nil t)))))))

;;; helheim-org-press-test.el ends here
