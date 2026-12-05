;;; helheim-typst-test.el --- Tests for helheim-typst -*- lexical-binding: t -*-
;;; Commentary:
;;
;; Run from the repository root:
;;
;;   emacs -Q --batch -L user-lisp/helheim/typst -L PATH/TO/dash \
;;     -L PATH/TO/typst-ts-mode \
;;     -l test/helheim-typst-test.el -f ert-run-tests-batch-and-exit
;;
;; The math and subscript tests need the Typst tree-sitter grammar, and
;; are skipped, with a note saying so, when it is not installed. To build
;; it into ~/.emacs.d/tree-sitter, where `emacs -Q' finds it:
;;
;;   emacs -Q --batch --eval '(progn (require (quote treesit))
;;     (add-to-list (quote treesit-language-source-alist)
;;                  (quote (typst "https://github.com/uben0/tree-sitter-typst")))
;;     (treesit-install-language-grammar (quote typst)))'
;;
;; The snippet and download tests need typst-ts-mode on the load path.
;;
;;; Code:

(require 'ert)
(load "helheim-typst-lib" nil t)

(defvar eglot-server-programs)
(defvar typst-ts-lsp-download-path)

(defmacro helheim-typst-test--with-buffer (text &rest body)
  "Run BODY in a buffer holding TEXT with a Typst parser.
A `|' in TEXT marks point and is removed."
  (declare (indent 1))
  `(with-temp-buffer
     (insert ,text)
     (goto-char (point-min))
     (search-forward "|")
     (delete-char -1)
     (treesit-parser-create 'typst)
     ,@body))

(defun helheim-typst-test--grammar-p ()
  (and (treesit-available-p)
       (treesit-language-available-p 'typst)))

(defun helheim-typst-test--require-grammar ()
  "Skip the current test, saying why, without the Typst grammar."
  (unless (helheim-typst-test--grammar-p)
    (ert-skip "the Typst tree-sitter grammar is not installed")))

(unless (helheim-typst-test--grammar-p)
  (message "helheim-typst-test: no Typst tree-sitter grammar, so the math \
and subscript tests are skipped; see the Commentary to build it"))

;;; Math context

(ert-deftest helheim-typst-in-math-inline ()
  (helheim-typst-test--require-grammar)
  (helheim-typst-test--with-buffer "Some $x|_1 + y$ text"
    (should (+typst-in-math-p))))

(ert-deftest helheim-typst-in-math-display ()
  (helheim-typst-test--require-grammar)
  (helheim-typst-test--with-buffer "$ sum_(i=0)^n |a_i $"
    (should (+typst-in-math-p))))

(ert-deftest helheim-typst-in-math-before-closing-dollar ()
  (helheim-typst-test--require-grammar)
  (helheim-typst-test--with-buffer "Some $x|$ text"
    (should (+typst-in-math-p))))

(ert-deftest helheim-typst-not-in-math-prose ()
  (helheim-typst-test--require-grammar)
  (helheim-typst-test--with-buffer "Some te|xt $x$"
    (should-not (+typst-in-math-p))))

(ert-deftest helheim-typst-not-in-math-on-delimiters ()
  (helheim-typst-test--require-grammar)
  (helheim-typst-test--with-buffer "Some |$x$ text"
    (should-not (+typst-in-math-p)))
  (helheim-typst-test--with-buffer "Some $x$| text"
    (should-not (+typst-in-math-p))))

(ert-deftest helheim-typst-not-in-math-nested-string ()
  (helheim-typst-test--require-grammar)
  (helheim-typst-test--with-buffer "$x \"i|f\" y$"
    (should-not (+typst-in-math-p))))

(ert-deftest helheim-typst-not-in-math-nested-code ()
  (helheim-typst-test--require-grammar)
  (helheim-typst-test--with-buffer "$#te|xt(\"a\")$"
    (should-not (+typst-in-math-p))))

(ert-deftest helheim-typst-in-math-inside-code ()
  (helheim-typst-test--require-grammar)
  (helheim-typst-test--with-buffer "#let y = $z| + 1$"
    (should (+typst-in-math-p))))

(ert-deftest helheim-typst-not-in-math-without-parser ()
  (with-temp-buffer
    (insert "$x$")
    (should-not (+typst-in-math-p 2))))

;;; Automatic subscripts

(defvar aas-transient-snippet-key)
(defvar aas-transient-snippet-condition-result)

(defun helheim-typst-test--type (key)
  "Type KEY at point the way aas expands a `+typst-insert-script' snippet.
Mirrors `aas-expand-snippet-maybe': insert KEY, call the condition with
point before it, and on success delete KEY and run the expansion."
  (insert key)
  (backward-char (length key))
  (let ((result (+typst-auto-script-condition)))
    (forward-char (length key))
    (when result
      (delete-char (- (length key)))
      (let ((aas-transient-snippet-key key)
            (aas-transient-snippet-condition-result result))
        (+typst-insert-script)))))

(defun helheim-typst-test--typing (text &rest keys)
  "Return TEXT, with `|' marking point, after typing KEYS there."
  (helheim-typst-test--with-buffer text
    (dolist (key keys) (helheim-typst-test--type key))
    (insert "|")
    (buffer-string)))

(ert-deftest helheim-typst-script-one ()
  (helheim-typst-test--require-grammar)
  (should (equal (helheim-typst-test--typing "$x|$" "1") "$x_1|$"))
  (should (equal (helheim-typst-test--typing "$a + x|$" "jj") "$a + x_j|$")))

(ert-deftest helheim-typst-script-extended ()
  (helheim-typst-test--require-grammar)
  (should (equal (helheim-typst-test--typing "$x|$" "1" "2") "$x_(12)|$"))
  (should (equal (helheim-typst-test--typing "$x^2|$" "5") "$x^(25)|$")))

(ert-deftest helheim-typst-script-paren ()
  (helheim-typst-test--require-grammar)
  (should (equal (helheim-typst-test--typing "$x|$" "1" "2" "3" "4")
                 "$x_(1234)|$")))

(ert-deftest helheim-typst-script-paren-only-plain-groups ()
  (helheim-typst-test--require-grammar)
  (should (equal (helheim-typst-test--typing "$x_(a)|$" "1") "$x_(a1)|$"))
  (should (equal (helheim-typst-test--typing "$sum_(i=1)|$" "0")
                 "$sum_(i=1)0|$"))
  (should (equal (helheim-typst-test--typing "$x^(-1)|$" "2") "$x^(-1)2|$")))

(ert-deftest helheim-typst-script-leaves-identifiers ()
  (helheim-typst-test--require-grammar)
  (should (equal (helheim-typst-test--typing "$alpha|$" "2") "$alpha2|$"))
  (should (equal (helheim-typst-test--typing "$vec.x|$" "1") "$vec.x1|$")))

(ert-deftest helheim-typst-script-leaves-prose ()
  (helheim-typst-test--require-grammar)
  (should (equal (helheim-typst-test--typing "Point x| here" "1")
                 "Point x1| here")))

;;; Snippets

(defconst helheim-typst-test--module
  (expand-file-name "../user-lisp/helheim/typst/helheim-typst.el"
                    (file-name-directory (or load-file-name buffer-file-name)))
  "The module file whose snippet table the tests read.")

(defun helheim-typst-test--snippet-triggers ()
  "Return the triggers of the math snippets in `helheim-typst'.
These are the strings after `:cond #'+typst-in-math-p' in the
`aas-set-snippets' call, up to the next keyword."
  (let (form)
    (with-temp-buffer
      (insert-file-contents helheim-typst-test--module)
      (condition-case nil
          (while (not form)
            (let ((f (read (current-buffer))))
              (when (and (eq (car-safe f) 'setup) (eq (cadr f) 'aas))
                (setq form f))))
        (end-of-file nil)))
    (let* ((call (car (seq-filter
                       (lambda (x) (eq (car-safe x) 'aas-set-snippets))
                       (cdr (assq :after-load (cddr form))))))
           (args (cdr (memq :cond call)))
           triggers)
      (setq args (cdr args))            ; skip the condition
      (while (and args (stringp (car args)))
        (push (car args) triggers)
        (setq args (cddr args)))
      (nreverse triggers))))

(ert-deftest helheim-typst-snippets-leave-symbol-names ()
  "No trigger appears inside the name of a Typst symbol.
aas expands as you type, so such a symbol could not be typed."
  (skip-unless (require 'typst-ts-symbols nil t))
  (let ((triggers (helheim-typst-test--snippet-triggers))
        (names (mapcar #'car (symbol-value 'typst-ts-symbol-alist))))
    (should (member "EX" triggers))
    (dolist (trigger triggers)
      (should-not (seq-find (lambda (name) (string-search trigger name))
                            names)))))

;;; Rendered math

(ert-deftest helheim-typst-overlay-maybe-without-typst ()
  "A missing `typst' program leaves the mode off instead of signalling."
  (let ((exec-path nil)
        (process-environment (cons "PATH=" process-environment))
        (called nil))
    (should (+typst-overlay-missing-requirement))
    (cl-letf (((symbol-function 'typst-overlay-mode)
               (lambda (&rest _) (setq called t) (user-error "Missing"))))
      (+typst-overlay-maybe))
    (should-not called)))

;;; Eglot

(ert-deftest helheim-typst-eglot-entry-modes ()
  (should (equal (+typst--eglot-entry-modes '(typst-ts-mode . ("tinymist")))
                 '(typst-ts-mode)))
  (should (equal (+typst--eglot-entry-modes
                  '(((typst-ts-mode :language-id "typst") foo-mode) . ("x")))
                 '(typst-ts-mode foo-mode))))

(ert-deftest helheim-typst-register-tinymist-adds-entry ()
  (let ((eglot-server-programs '((python-mode . ("pylsp")))))
    (+typst-register-tinymist)
    (should (+typst-eglot-server-registered-p 'typst-ts-mode))
    (should (equal (cdr (car eglot-server-programs)) '+typst-tinymist-contact))))

(ert-deftest helheim-typst-tinymist-program-downloaded ()
  "Without `tinymist' on PATH, the downloaded binary is used."
  (skip-unless (require 'typst-ts-lsp nil t))
  (let* ((dir (make-temp-file "helheim-typst" t))
         (typst-ts-lsp-download-path (expand-file-name "tinymist" dir))
         (exec-path nil)
         (process-environment (cons "PATH=" process-environment)))
    (unwind-protect
        (progn
          (should (equal (+typst-tinymist-program) "tinymist"))
          (write-region "" nil typst-ts-lsp-download-path)
          (set-file-modes typst-ts-lsp-download-path #o755)
          (should (equal (+typst-tinymist-program) typst-ts-lsp-download-path))
          (should (equal (car (+typst-tinymist-contact nil))
                         typst-ts-lsp-download-path)))
      (delete-directory dir t))))

(ert-deftest helheim-typst-register-tinymist-keeps-existing-entry ()
  (let* ((existing '((typst-ts-mode) . ("my-tinymist")))
         (eglot-server-programs (list existing)))
    (+typst-register-tinymist)
    (should (equal eglot-server-programs (list existing)))))

;;; helheim-typst-test.el ends here
