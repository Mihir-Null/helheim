;;; helheim-setup-test.el --- Tests for the `helheim-setup' macro -*- lexical-binding: t; -*-
;;; Commentary:
;;
;; Expansion and behavior tests for user-lisp/helheim/00-core/helheim-setup.el.
;; They need only `dash' and the 00-core directory on the `load-path':
;;
;;   emacs -Q --batch -L var/elpaca/builds/dash -L user-lisp/helheim/00-core \
;;         -l test/helheim-setup-test.el -f ert-run-tests-batch-and-exit
;;
;; or, with every installed package: bash test/run-ert.sh helheim-setup
;;
;;; Code:

(require 'ert)
(require 'cl-lib)

;; Defined in helheim-core.el, which cannot be loaded here: it installs
;; packages. Declared special so that the tests can `let'-bind it.
(defvar helheim-package-manager nil)

(require 'helheim-setup)

;;; Helpers

(defmacro helheim-setup-test--with-manager (manager &rest body)
  "Evaluate BODY with `helheim-package-manager' bound to MANAGER."
  (declare (indent 1))
  `(let ((helheim-package-manager ,manager))
     ,@body))

(defun helheim-setup-test--expand (form &optional manager)
  "Return the expansion of the setup FORM under package MANAGER.
MANAGER defaults to `elpaca'; the symbol `none' stands for nil."
  (helheim-setup-test--with-manager (pcase manager
                                      ('nil 'elpaca)
                                      ('none nil)
                                      (_ manager))
    ;; One step only, so that `unless' and friends stay readable. `setup'
    ;; is an alias, which `macroexpand-1' resolves as a step of its own.
    (macroexpand-1 (cons 'helheim-setup (cdr form)))))

(defun helheim-setup-test--body (form &optional manager)
  "Return the forms of FORM's expansion inside the disabled-packages guard.
Note that a body made of a single `progn' is spliced into the guard."
  (pcase (helheim-setup-test--expand form manager)
    (`(unless (memq ',_ helheim-disabled-packages) . ,body) body)
    (expansion (ert-fail (list "no disabled-packages guard" expansion)))))

(defun helheim-setup-test--error (form &optional manager)
  "Return the message of the error that expanding FORM signals, or nil."
  (condition-case err
      (progn (helheim-setup-test--expand form manager) nil)
    (error (error-message-string err))))

(defmacro helheim-setup-test--with-warnings (var &rest body)
  "Evaluate BODY, collecting (TYPE MESSAGE LEVEL) of each warning in VAR.
`debug-on-error' is off, as it is in a normal session: ERT turns it on,
which would make every demoted error enter the debugger."
  (declare (indent 1))
  `(let ((,var nil)
         (debug-on-error nil)
         (helheim-setup-demote-errors t))
     (cl-letf (((symbol-function 'display-warning)
                (lambda (type message &optional level &rest _)
                  (push (list type message level) ,var))))
       ,@body)))

(defmacro helheim-setup-test--with-elpaca-stub (&rest body)
  "Evaluate BODY with `elpaca' replaced by a macro that runs its body at once."
  (declare (indent 0))
  `(cl-letf (((symbol-function 'elpaca)
              (cons 'macro (lambda (_order &rest forms)
                             (macroexp-progn forms)))))
     ,@body))

;;; The macro itself

(ert-deftest helheim-setup-plain-body ()
  "Without keywords the body is passed through, behind the disabled guard."
  (should (equal (helheim-setup-test--expand '(setup foo (a) (b 1)))
                 '(unless (memq 'foo helheim-disabled-packages)
                    (a) (b 1))))
  ;; `setup' is an alias of `helheim-setup'.
  (should (equal (macroexpand-1 '(setup foo (a)))
                 '(helheim-setup foo (a)))))

(ert-deftest helheim-setup-name-must-be-symbol ()
  (should-error (macroexpand-1 '(helheim-setup "foo" (a)))))

(ert-deftest helheim-setup-disabled-packages-is-checked-at-run-time ()
  "A block named in `helheim-disabled-packages' does nothing when evaluated."
  (let* ((ran nil)
         (form `(setup foo (:when t) (funcall ,(lambda () (setq ran t)))))
         ;; Expand once, as the byte compiler would, then change the option.
         (expansion (helheim-setup-test--expand form)))
    (let ((helheim-disabled-packages '(bar foo)))
      (eval expansion t)
      (should-not ran))
    (let ((helheim-disabled-packages '(bar)))
      (eval expansion t)
      (should ran))))

(ert-deftest helheim-setup-disabled-package-is-not-installed ()
  "The guard encloses the installation too."
  (pcase (helheim-setup-test--expand '(setup foo (:install t) (a)))
    (`(unless (memq 'foo helheim-disabled-packages) (elpaca 'foo . ,_)) t)
    (expansion (ert-fail expansion))))

(ert-deftest helheim-setup-unknown-keyword ()
  "A typo in a keyword is an expansion error naming the form and the keyword."
  (let ((message (helheim-setup-test--error '(setup foo (:bnid "a" 'b)))))
    (should (string-match-p "in (setup foo)" message))
    (should (string-match-p "unknown keyword `:bnid'" message))
    (should (string-match-p ":bind" message)))
  ;; Also inside the keywords that take a body.
  (dolist (form '((setup foo (:after-load (:bogus 1)))
                  (setup foo (:defer (:bogus 1)))
                  (setup foo (:after-init (:bogus 1)))
                  (setup foo (:keymap foo-map (:bogus 1)))))
    (should (string-match-p "unknown keyword `:bogus'"
                            (helheim-setup-test--error form))))
  ;; A keyword that is not in function position is data, not a mistake.
  (should-not (helheim-setup-test--error
               '(setup foo (condition-case nil (a) (:success (b)))))))

(ert-deftest helheim-setup-expansion-errors-name-the-form ()
  (should (string-prefix-p "helheim-setup: in (setup foo): "
                           (helheim-setup-test--error
                            '(setup foo (:keymap "not-a-map" (a)))))))

(ert-deftest helheim-setup-define-repeatable ()
  "A repeatable keyword reports a wrong number of arguments by name."
  (should (equal (helheim-setup-test--body '(setup foo (:require a b)))
                 '((require 'a) (require 'b))))
  (should (string-match-p "`:setopt' takes its arguments in groups of 2, got 3"
                          (helheim-setup-test--error
                           '(setup foo (:setopt a 1 b))))))

;;; :when

(ert-deftest helheim-setup-when ()
  (should (equal (helheim-setup-test--body '(setup foo (:when (p)) (a)))
                 '((when (p) (a))))))

(ert-deftest helheim-setup-when-nil-disables-the-block ()
  (should (equal (helheim-setup-test--body '(setup foo (:when nil) (a)))
                 '((when nil (a)))))
  (let ((ran nil))
    (eval `(setup foo (:when nil) (funcall ,(lambda () (setq ran t)))) t)
    (should-not ran)))

(ert-deftest helheim-setup-several-when-forms-compose ()
  (should (equal (helheim-setup-test--body
                  '(setup foo (:when (p)) (a) (:when (q))))
                 '((when (and (p) (q)) (a))))))

(ert-deftest helheim-setup-when-guards-installation ()
  (should (equal (helheim-setup-test--body
                  '(setup foo (:install t) (:when (p))))
                 '((when (p) (elpaca 'foo))))))

(ert-deftest helheim-setup-package-queued-p ()
  "Only Elpaca has a queue to ask; a queued package gives t."
  (cl-letf (((symbol-function 'elpaca-get)
             (lambda (id) (and (eq id 'queued) 'an-order))))
    (let ((helheim-package-manager 'elpaca))
      (should (eq t (helheim-setup-package-queued-p 'queued)))
      (should-not (helheim-setup-package-queued-p 'other)))
    (let ((helheim-package-manager 'straight))
      (should-not (helheim-setup-package-queued-p 'queued)))
    (let ((helheim-package-manager nil))
      (should-not (helheim-setup-package-queued-p 'queued)))))

(ert-deftest helheim-setup-docstrings-quote-symbols-for-copying ()
  "The escape before a quoted symbol in a docstring needs two backslashes.
With one, the reader drops the backslash, and the help buffer shows an
equals sign in front of the symbol: text that cannot be copied."
  (let (broken)
    (mapatoms
     (lambda (symbol)
       (when (string-prefix-p "helheim-setup" (symbol-name symbol))
         (dolist (doc (list (and (fboundp symbol)
                                 (documentation symbol t))
                            (documentation-property
                             symbol 'variable-documentation t)))
           (when (and (stringp doc) (string-match-p "[^\\\\]='" doc))
             (push symbol broken))))))
    (should-not broken)))

(ert-deftest helheim-setup-shared-package-is-ordered-once ()
  "The modules that share aas order it only when it is not queued yet."
  (dolist (file '("helheim-latex.el"))
    (with-temp-buffer
      (insert-file-contents (locate-library file))
      (let (installs guarded)
        (condition-case nil
            (while t
              (let ((form (read (current-buffer))))
                (when (and (eq (car-safe form) 'setup) (eq (cadr form) 'aas)
                           (assq :install (cddr form)))
                  (push form installs)
                  (when (equal (assq :when (cddr form))
                               '(:when (not (helheim-setup-package-queued-p
                                             'aas))))
                    (push form guarded)))))
          (end-of-file nil))
        (should (= 1 (length installs)))
        (should (equal installs guarded))
        ;; Nothing but the order: the body would be lost with the order.
        (should (= 4 (length (car installs))))))))

;;; :after

(ert-deftest helheim-setup-after ()
  (should (equal (helheim-setup-test--body '(setup foo (:after bar baz) (a)))
                 '((with-eval-after-load 'bar
                     (with-eval-after-load 'baz
                       (helheim-setup--protect foo nil (a))))))))

(ert-deftest helheim-setup-several-after-forms-compose ()
  (should (equal (helheim-setup-test--body
                  '(setup foo (:after bar) (a) (:after baz qux)))
                 '((with-eval-after-load 'bar
                     (with-eval-after-load 'baz
                       (with-eval-after-load 'qux
                         (helheim-setup--protect foo nil (a)))))))))

(ert-deftest helheim-setup-after-rejects-non-symbols ()
  (should (string-match-p "`:after' takes unquoted feature symbols"
                          (helheim-setup-test--error
                           '(setup foo (:after 'bar) (a))))))

;;; :install, :elpaca, :straight

(ert-deftest helheim-setup-install-elpaca ()
  (should (equal (helheim-setup-test--body '(setup foo (:install t)))
                 '((elpaca 'foo))))
  (should (equal (helheim-setup-test--body
                  '(setup foo (:install bar :host github :repo "x/bar") (a)))
                 '((elpaca '(bar :host github :repo "x/bar")
                     (helheim-setup--protect foo nil (a))))))
  ;; (:install nil): a built-in feature, nothing to install or defer.
  (should (equal (helheim-setup-test--body '(setup foo (:install nil) (a)))
                 '((a)))))

(ert-deftest helheim-setup-several-install-forms-compose ()
  "Every package is queued; the body goes to the last one."
  (should (equal (helheim-setup-test--body
                  '(setup foo
                     (:install a)
                     (:install b :host github :repo "x/b")
                     (c)))
                 '((elpaca 'a)
                   (elpaca '(b :host github :repo "x/b")
                     (helheim-setup--protect foo nil (c)))))))

(ert-deftest helheim-setup-install-straight ()
  (should (equal (helheim-setup-test--body
                  '(setup foo (:install t) (a)) 'straight)
                 '((straight-use-package
                    (helheim-setup-straight-recipe 'foo 'nil))
                   (a))))
  (should (equal (helheim-setup-test--body
                  '(setup foo (:install bar :repo "~/src/bar")) 'straight)
                 '((straight-use-package
                    (helheim-setup-straight-recipe
                     'bar '(:repo "~/src/bar"))))))
  (should (equal (helheim-setup-test--body
                  '(setup foo (:install nil)) 'straight)
                 '((straight-use-package '(foo :type built-in))))))

(ert-deftest helheim-setup-install-without-package-manager ()
  "With no package manager `:install' does nothing (the test suites use this)."
  (helheim-setup-test--with-manager nil
    (should (equal (macroexpand-1 '(helheim-setup foo (:install t) (a)))
                   '(unless (memq 'foo helheim-disabled-packages) (a))))))

(ert-deftest helheim-setup-install-rejects-unknown-package-manager ()
  (should (string-match-p
           "`helheim-package-manager' must be `elpaca' or `straight', got bogus"
           (helheim-setup-test--error '(setup foo (:install t)) 'bogus))))

(ert-deftest helheim-setup-install-rejects-odd-recipe ()
  (should (string-match-p "recipe is not a property list"
                          (helheim-setup-test--error
                           '(setup foo (:install bar :host))))))

(ert-deftest helheim-setup-manager-specific-keywords ()
  (should (equal (helheim-setup-test--body '(setup foo (:straight t) (a)))
                 '((a))))
  (should (equal (helheim-setup-test--body '(setup foo (:elpaca t) (a))
                                           'straight)
                 '((a))))
  (should (equal (helheim-setup-test--body
                  '(setup foo (:straight bar :type git)) 'straight)
                 '((straight-use-package '(bar :type git))))))

(ert-deftest helheim-setup-straight-recipe ()
  "The straight recipe is computed at run time from `helheim-package-recipes'."
  (let ((helheim-package-recipes nil))
    (should (eq (helheim-setup-straight-recipe 'foo nil) 'foo))
    (should (equal (helheim-setup-straight-recipe
                    'foo '(:host github :repo "x/foo"))
                   '(foo :host github :repo "x/foo")))
    ;; A local path in Elpaca's :repo is straight's :local-repo.
    (should (equal (helheim-setup-straight-recipe 'foo '(:repo "~/src/foo"))
                   '(foo :local-repo "~/src/foo"))))
  (let ((helheim-package-recipes '((foo :repo "me/foo" :branch "dev")
                                   (bar :host github :repo "me/bar")))
        (declared '(:host github :repo "x/foo" :files ("*.el"))))
    (should (equal (helheim-setup-straight-recipe 'foo declared)
                   '(foo :host github :repo "me/foo" :files ("*.el")
                         :branch "dev")))
    ;; The declared recipe of the module is not modified.
    (should (equal declared '(:host github :repo "x/foo" :files ("*.el"))))
    ;; An override also applies to (:install t).
    (should (equal (helheim-setup-straight-recipe 'bar nil)
                   '(bar :host github :repo "me/bar")))
    (should (eq (helheim-setup-straight-recipe 'baz nil) 'baz))))

;;; :require

(ert-deftest helheim-setup-require ()
  (should (equal (helheim-setup-test--body '(setup foo (:require t)))
                 '((require 'foo))))
  (should (equal (helheim-setup-test--body '(setup foo (:require bar)))
                 '((require 'bar)))))

;;; :hook

(ert-deftest helheim-setup-hook-documented-shapes ()
  (should (equal (helheim-setup-test--body '(setup foo (:hook a-hook f)))
                 '((add-hook 'a-hook 'f))))
  (should (equal (helheim-setup-test--body '(setup foo (:hook a-hook (f g))))
                 '((add-hook 'a-hook 'f) (add-hook 'a-hook 'g))))
  (should (equal (helheim-setup-test--body '(setup foo (:hook (a-hook b-hook) f)))
                 '((add-hook 'a-hook 'f) (add-hook 'b-hook 'f))))
  (should (equal (helheim-setup-test--body
                  '(setup foo (:hook (a-hook b-hook) (f g))))
                 '((add-hook 'a-hook 'f) (add-hook 'b-hook 'f)
                   (add-hook 'a-hook 'g) (add-hook 'b-hook 'g))))
  ;; No function: the mode of the feature.
  (should (equal (helheim-setup-test--body '(setup foo (:hook a-hook)))
                 '((add-hook 'a-hook 'foo-mode))))
  (should (equal (helheim-setup-test--body '(setup foo-mode (:hook a-hook)))
                 '((add-hook 'a-hook 'foo-mode)))))

(ert-deftest helheim-setup-hook-lambda ()
  (pcase (helheim-setup-test--body '(setup foo (:hook a-hook (lambda () 1))))
    (`((add-hook 'a-hook (function (lambda () 1)))) t)
    (body (ert-fail body)))
  ;; Several hooks share one closure.
  (pcase (helheim-setup-test--body
          '(setup foo (:hook (a-hook b-hook) (lambda () 1))))
    (`((let ((,var (function (lambda () 1))))
         (add-hook 'a-hook ,var1)
         (add-hook 'b-hook ,var2)))
     (should (eq var var1))
     (should (eq var var2)))
    (body (ert-fail body))))

(ert-deftest helheim-setup-hook-accepts-quoted-symbols ()
  "\\=' and #\\=' are stripped from hooks and functions; nothing else is added."
  (dolist (form '((setup foo (:hook a-hook #'f))
                  (setup foo (:hook a-hook 'f))
                  (setup foo (:hook 'a-hook 'f))
                  (setup foo (:hook 'a-hook #'f))
                  (setup foo (:hook #'a-hook f))))
    (should (equal (helheim-setup-test--body form)
                   '((add-hook 'a-hook 'f)))))
  (should (equal (helheim-setup-test--body
                  '(setup foo (:hook (a-hook 'b-hook) (f #'g))))
                 '((add-hook 'a-hook 'f) (add-hook 'b-hook 'f)
                   (add-hook 'a-hook 'g) (add-hook 'b-hook 'g))))
  (should (equal (helheim-setup-test--body
                  '(setup foo (:hook '(a-hook b-hook) '(f))))
                 '((add-hook 'a-hook 'f) (add-hook 'b-hook 'f))))
  ;; A quoted hook with a lambda, and a sharp-quoted lambda.
  (pcase (helheim-setup-test--body
          '(setup foo (:hook 'a-hook (lambda () 1))))
    (`((add-hook 'a-hook (function (lambda () 1)))) t)
    (body (ert-fail body)))
  (pcase (helheim-setup-test--body
          '(setup foo (:hook a-hook #'(lambda () 1))))
    (`((add-hook 'a-hook (function (lambda () 1)))) t)
    (body (ert-fail body))))

(ert-deftest helheim-setup-hook-quoted-adds-only-the-named-function ()
  "Evaluate a quoted `:hook': the hook must not receive `quote' or `function'."
  (defvar helheim-setup-test--a-hook)
  (let ((helheim-setup-test--a-hook nil))
    (eval '(setup foo (:hook 'helheim-setup-test--a-hook #'ignore)) t)
    (should (equal helheim-setup-test--a-hook '(ignore)))
    (should-not (boundp 'quote))))

(ert-deftest helheim-setup-hook-rejects-bad-arguments ()
  (dolist (form '((setup foo (:hook nil f))
                  (setup foo (:hook "a-hook" f))
                  (setup foo (:hook (a-hook nil) f))
                  (setup foo (:hook :a-hook f))
                  (setup foo (:hook a-hook 3))
                  (setup foo (:hook a-hook (f 3)))
                  (setup foo (:hook a-hook "f"))))
    (let ((message (helheim-setup-test--error form)))
      (should (stringp message))
      (should (string-match-p "in (setup foo): `:hook'" message)))))

;;; :after-init

(defun helheim-setup-test--after-init-hooks (form &optional manager)
  "Return the hooks that the `add-hook' forms of FORM's expansion name."
  (let (hooks)
    (cl-labels ((walk (tree)
                  (pcase tree
                    (`(add-hook ',hook . ,_) (push hook hooks))
                    ((pred consp) (walk (car tree)) (walk (cdr tree))))))
      (walk (helheim-setup-test--body form manager)))
    (nreverse hooks)))

(defun helheim-setup-test--run-after-init (form)
  "Evaluate FORM under straight.el, then run what it put on `after-init-hook'."
  (helheim-setup-test--with-manager 'straight
    (let ((after-init-hook nil))
      (eval form t)
      (run-hooks 'after-init-hook))))

(ert-deftest helheim-setup-after-init-hook-follows-package-manager ()
  (should (equal (helheim-setup-test--after-init-hooks
                  '(setup foo (:after-init foo-mode)) 'elpaca)
                 '(elpaca-after-init-hook)))
  (should (equal (helheim-setup-test--after-init-hooks
                  '(setup foo (:after-init foo-mode)) 'straight)
                 '(after-init-hook)))
  (should (equal (helheim-setup-test--after-init-hooks
                  '(setup foo (:after-init foo-mode)) 'none)
                 '(after-init-hook))))

(ert-deftest helheim-setup-after-init-keeps-every-function ()
  "Each symbol gets its own hook entry; none is dropped."
  (should (equal (helheim-setup-test--after-init-hooks
                  '(setup foo (:after-init a-mode #'b-mode 'c-mode)) 'straight)
                 '(after-init-hook after-init-hook after-init-hook)))
  (let (calls)
    (cl-letf (((symbol-function 'helheim-setup-test--a)
               (lambda () (push 'a calls)))
              ((symbol-function 'helheim-setup-test--b)
               (lambda () (push 'b calls))))
      (helheim-setup-test--run-after-init
       '(setup foo (:after-init helheim-setup-test--a
                                #'helheim-setup-test--b))))
    (should (equal (sort calls #'string<) '(a b)))))

(ert-deftest helheim-setup-after-init-lambda-and-body ()
  (let (calls)
    (helheim-setup-test--run-after-init
     `(setup foo
        (:after-init (lambda () (funcall ,(lambda () (push 'lambda calls)))))
        (:after-init
          (funcall ,(lambda () (push 'first calls)))
          (funcall ,(lambda () (push 'second calls))))))
    (should (equal (sort calls #'string<) '(first lambda second)))))

(ert-deftest helheim-setup-after-init-rejects-mixed-arguments ()
  (should (string-match-p "cannot be followed by forms"
                          (helheim-setup-test--error
                           '(setup foo (:after-init a-mode (b))))))
  (should (string-match-p "a lambda cannot be followed"
                          (helheim-setup-test--error
                           '(setup foo (:after-init (lambda () 1) (b))))))
  (should (string-match-p "needs a function or a body"
                          (helheim-setup-test--error
                           '(setup foo (:after-init))))))

(ert-deftest helheim-setup-after-init-error-does-not-stop-the-hook ()
  "A failing function is reported under its setup name; the others still run."
  (let (calls)
    (helheim-setup-test--with-warnings warnings
      (helheim-setup-test--run-after-init
       `(progn
          (setup good (:after-init (funcall ,(lambda () (push 'good calls)))))
          (setup bad (:after-init helheim-setup-test--no-such-function))
          (setup fine (:after-init (funcall ,(lambda () (push 'fine calls)))))))
      (should (equal (sort calls #'string<) '(fine good)))
      (should (= (length warnings) 1))
      (pcase-let ((`(,type ,message ,level) (car warnings)))
        (should (eq type 'helheim))
        (should (eq level :error))
        (should (string-match-p "(setup bad) :after-init failed" message))
        (should (string-match-p "helheim-setup-test--no-such-function"
                                message))))))

;;; Errors in deferred bodies

(ert-deftest helheim-setup-report-error-levels ()
  "The warning is of level :error, so `warning-minimum-level' :error shows it."
  (helheim-setup-test--with-warnings warnings
    (helheim-setup-report-error 'foo ":after-load" '(error "Boom"))
    (helheim-setup-report-error 'foo nil '(error "Boom"))
    (helheim-setup-report-error nil "deferred task" '(error "Boom"))
    (should (equal (nreverse warnings)
                   '((helheim "(setup foo) :after-load failed: Boom" :error)
                     (helheim "(setup foo) failed: Boom" :error)
                     (helheim "Helheim deferred task failed: Boom" :error))))))

(ert-deftest helheim-setup-demote-errors-can-be-turned-off ()
  (let ((helheim-setup-demote-errors nil))
    (should-error (helheim-setup-report-error 'foo nil '(wrong-type-argument x))
                  :type 'wrong-type-argument)))

(ert-deftest helheim-setup-elpaca-body-error-is-reported ()
  "An error in a body queued by Elpaca names the setup block."
  (let (after)
    (helheim-setup-test--with-warnings warnings
      (helheim-setup-test--with-elpaca-stub
        (helheim-setup-test--with-manager 'elpaca
          (eval '(setup broken (:install t) (error "No such thing")) t)
          (eval `(setup next (:install t)
                   (funcall ,(lambda () (setq after t))))
                t)))
      (should after)
      (should (equal warnings
                     '((helheim "(setup broken) failed: No such thing"
                                :error)))))))

(ert-deftest helheim-setup-plain-body-error-is-not-caught ()
  "A body that runs in place signals as usual."
  (let ((debug-on-error nil))
    (should-error (eval '(setup foo (error "Loud")) t))))

(ert-deftest helheim-setup-after-load-error-is-reported ()
  (helheim-setup-test--with-warnings warnings
    ;; `ert' is loaded, so the body runs at once.
    (eval '(setup ert (:after-load (error "Late failure"))) t)
    (should (equal warnings
                   '((helheim "(setup ert) :after-load failed: Late failure"
                              :error))))))

(ert-deftest helheim-setup-after-load-expansion ()
  (pcase (helheim-setup-test--body '(setup foo (:after-load (a) (b))))
    (`((eval-after-load 'foo . ,_)) t)
    (body (ert-fail body))))

;;; :defer

(defmacro helheim-setup-test--with-defer-state (&rest body)
  "Evaluate BODY with a private deferred-task queue and fake idle timers.
Inside BODY, `timers' is the list of (SECS FUNCTION) requested so far,
newest first."
  (declare (indent 0))
  `(let ((helheim-deferred-tasks nil)
         (helheim--deferred-tasks-timer nil)
         (helheim--deferred-tasks-started nil)
         (helheim-initial-deferred-task-timeout 2.0)
         (helheim-deferred-task-timeout 0.75)
         (timers nil))
     (cl-letf (((symbol-function 'run-with-idle-timer)
                (lambda (secs _repeat function &rest _)
                  (push (list secs function) timers)
                  (timer-create))))
       ,@body)))

(ert-deftest helheim-setup-defer-waits-for-startup ()
  "Before startup tasks only queue up; startup schedules the first one."
  (helheim-setup-test--with-defer-state
    (let (calls)
      (helheim-defer (lambda () (push 1 calls)))
      (helheim-defer (lambda () (push 2 calls)))
      (should-not timers)
      (should-not calls)
      (helheim-schedule-deferred-tasks)
      (should (equal (mapcar #'car timers) '(2.0)))
      ;; The timer fires: one task per timer, in registration order.
      (funcall (cadr (car timers)))
      (should (equal calls '(1)))
      (should (equal (mapcar #'car timers) '(0.75 2.0)))
      (funcall (cadr (car timers)))
      (should (equal calls '(2 1)))
      (should-not helheim-deferred-tasks)
      (should (= (length timers) 2)))))

(ert-deftest helheim-setup-defer-after-startup-is-scheduled ()
  "A task registered after startup is not lost."
  (helheim-setup-test--with-defer-state
    (helheim-schedule-deferred-tasks) ; startup, with nothing queued
    (should-not timers)
    (let (calls)
      (helheim-defer (lambda () (push 1 calls)))
      (should (equal (mapcar #'car timers) '(0.75)))
      ;; A second task does not start a second timer.
      (helheim-defer (lambda () (push 2 calls)))
      (should (= (length timers) 1))
      (funcall (cadr (car timers)))
      (funcall (cadr (car timers)))
      (should (equal calls '(2 1))))))

(ert-deftest helheim-setup-defer-nil-timeout-runs-immediately ()
  "nil disables deferral; it must never reach `run-with-idle-timer'."
  (helheim-setup-test--with-defer-state
    (let ((helheim-initial-deferred-task-timeout nil)
          calls)
      (helheim-defer (lambda () (push 1 calls)))
      (should (equal calls '(1)))
      (should-not timers)))
  ;; Set to nil after some tasks were queued: startup drains the queue.
  (helheim-setup-test--with-defer-state
    (let (calls)
      (helheim-defer (lambda () (push 1 calls)))
      (helheim-defer (lambda () (push 2 calls)))
      (setq helheim-initial-deferred-task-timeout nil)
      (helheim-schedule-deferred-tasks)
      (should (equal calls '(2 1)))
      (should-not timers))))

(ert-deftest helheim-setup-defer-keyword-reports-errors ()
  (helheim-setup-test--with-defer-state
    (helheim-setup-test--with-warnings warnings
      (let ((helheim-initial-deferred-task-timeout nil)
            after)
        (eval '(setup foo (:defer (error "Deferred failure"))) t)
        (eval `(setup bar (:defer (funcall ,(lambda () (setq after t))))) t)
        (should after)
        (should (equal warnings
                       '((helheim "(setup foo) :defer failed: Deferred failure"
                                  :error))))))))

(ert-deftest helheim-setup-defer-task-error-does-not-stop-the-queue ()
  (helheim-setup-test--with-defer-state
    (helheim-setup-test--with-warnings warnings
      (let (calls)
        (helheim-defer (lambda () (error "Plain task failure")))
        (helheim-defer (lambda () (push 2 calls)))
        (helheim-schedule-deferred-tasks)
        (funcall (cadr (car timers)))
        (funcall (cadr (car timers)))
        (should (equal calls '(2)))
        (should (equal (mapcar #'cadr warnings)
                       '("Helheim deferred task failed: Plain task failure")))))))

;;; :setopt and `helheim-setopt'

(ert-deftest helheim-setup-setopt-expansion ()
  (should (equal (helheim-setup-test--body '(setup foo (:setopt a 1 b (c))))
                 '((helheim-setopt 'a 1) (helheim-setopt 'b (c)))))
  (should (string-match-p "`:setopt': attempting to set a non-symbol: \"x\""
                          (helheim-setup-test--error
                           '(setup foo (:setopt "x" 1))))))

(defmacro helheim-setup-test--with-fresh-variables (symbols &rest body)
  "Evaluate BODY, then wipe the value and properties of SYMBOLS."
  (declare (indent 1))
  `(unwind-protect
       (progn ,@body)
     (dolist (symbol ',symbols)
       (makunbound symbol)
       (setplist symbol nil))))

(ert-deftest helheim-setopt-row-1-user-setopt-wins ()
  (helheim-setup-test--with-fresh-variables (helheim-setup-test--v1)
    ;; `setopt' before the library is loaded, to the future standard value.
    (eval '(setopt helheim-setup-test--v1 nil) t)
    (should-not (helheim-setopt 'helheim-setup-test--v1 t))
    (eval '(defcustom helheim-setup-test--v1 nil "Doc." :type 'boolean
             :group 'helheim-setup) t)
    (should-not (helheim-setopt 'helheim-setup-test--v1 t))
    (should (eq (symbol-value 'helheim-setup-test--v1) nil))))

(ert-deftest helheim-setopt-row-1-saved-customize-value-wins ()
  (helheim-setup-test--with-fresh-variables (helheim-setup-test--v2)
    ;; custom.el was read before the library is loaded.
    (custom-set-variables '(helheim-setup-test--v2 3))
    (should-not (helheim-setopt 'helheim-setup-test--v2 9))
    (eval '(defcustom helheim-setup-test--v2 1 "Doc." :type 'integer
             :group 'helheim-setup) t)
    (should (= (symbol-value 'helheim-setup-test--v2) 3))
    (should-not (helheim-setopt 'helheim-setup-test--v2 9))
    (should (= (symbol-value 'helheim-setup-test--v2) 3))))

(ert-deftest helheim-setopt-row-2-unbound-variable-is-set ()
  (helheim-setup-test--with-fresh-variables (helheim-setup-test--v3)
    (should (helheim-setopt 'helheim-setup-test--v3 5))
    ;; The later `defcustom' keeps the value.
    (eval '(defcustom helheim-setup-test--v3 1 "Doc." :type 'integer
             :group 'helheim-setup) t)
    (should (= (symbol-value 'helheim-setup-test--v3) 5))))

(ert-deftest helheim-setopt-row-3-loaded-option ()
  (helheim-setup-test--with-fresh-variables (helheim-setup-test--v4
                                             helheim-setup-test--v5)
    (let (set-calls)
      (eval `(defcustom helheim-setup-test--v4 1 "Doc." :type 'integer
               :group 'helheim-setup
               :set ,(lambda (symbol value)
                       (push value set-calls)
                       (set-default symbol value)))
            t)
      (setq set-calls nil)
      ;; 3a. At its standard value: set, through the `custom-set' function.
      (should (helheim-setopt 'helheim-setup-test--v4 7))
      (should (= (symbol-value 'helheim-setup-test--v4) 7))
      (should (equal set-calls '(7)))
      ;; A second module default does not override the first.
      (should-not (helheim-setopt 'helheim-setup-test--v4 8))
      (should (= (symbol-value 'helheim-setup-test--v4) 7)))
    ;; 3b. Changed by the user with `setq': kept.
    (eval '(defcustom helheim-setup-test--v5 1 "Doc." :type 'integer
             :group 'helheim-setup) t)
    (set-default 'helheim-setup-test--v5 2)
    (should-not (helheim-setopt 'helheim-setup-test--v5 7))
    (should (= (symbol-value 'helheim-setup-test--v5) 2))))

(ert-deftest helheim-setopt-row-3-compares-the-default-value ()
  "A buffer-local value does not hide an untouched default."
  (helheim-setup-test--with-fresh-variables (helheim-setup-test--v6)
    (eval '(defcustom helheim-setup-test--v6 1 "Doc." :type 'integer
             :group 'helheim-setup) t)
    (with-temp-buffer
      (set (make-local-variable 'helheim-setup-test--v6) 99)
      (should (helheim-setopt 'helheim-setup-test--v6 7))
      (should (= (symbol-value 'helheim-setup-test--v6) 99)))
    (should (= (default-value 'helheim-setup-test--v6) 7))))

(ert-deftest helheim-setopt-row-4-defvar-without-standard-value ()
  "A plain `defvar' with a non-nil value used to be skipped silently."
  (helheim-setup-test--with-fresh-variables (helheim-setup-test--v7
                                             helheim-setup-test--v8)
    (eval '(defvar helheim-setup-test--v7 10 "Doc.") t)
    (should (helheim-setopt 'helheim-setup-test--v7 20))
    (should (= (symbol-value 'helheim-setup-test--v7) 20))
    (eval '(defvar helheim-setup-test--v8 '((a . b)) "Doc.") t)
    (should (helheim-setopt 'helheim-setup-test--v8 nil))
    (should (null (symbol-value 'helheim-setup-test--v8)))))

(ert-deftest helheim-setopt-row-4-real-variables ()
  "The cases from the review: a preloaded defvar and an autoloaded defcustom."
  ;; `completion-category-defaults' is a defvar of minibuffer.el.
  (should-not (get 'completion-category-defaults 'standard-value))
  (let ((completion-category-defaults '((buffer (styles basic)))))
    (should (helheim-setopt 'completion-category-defaults nil))
    (should (null completion-category-defaults)))
  ;; `custom-file' is an autoloaded defcustom: bound, special, and without
  ;; a standard value until cus-edit.el is loaded.
  (unless (get 'custom-file 'standard-value)
    (let ((custom-file nil))
      (should (helheim-setopt 'custom-file "/tmp/custom.el"))
      (should (equal custom-file "/tmp/custom.el")))))

(ert-deftest helheim-setopt-row-5-early-setq-wins ()
  "The user's (setq VAR nil) before the library is loaded is respected."
  (helheim-setup-test--with-fresh-variables (helheim-setup-test--v9
                                             helheim-setup-test--v10)
    (set-default 'helheim-setup-test--v9 nil)
    (should-not (helheim-setopt 'helheim-setup-test--v9 t))
    (should (null (symbol-value 'helheim-setup-test--v9)))
    (set-default 'helheim-setup-test--v10 'mine)
    (should-not (helheim-setopt 'helheim-setup-test--v10 'theirs))
    (should (eq (symbol-value 'helheim-setup-test--v10) 'mine))))

;;; Key binding keywords

(ert-deftest helheim-setup-bind ()
  (should (equal (helheim-setup-test--body
                  '(setup foo (:bind "a" 'cmd [f5] #'other)))
                 '((hel-keymap-set foo-mode-map "a" 'cmd "<f5>" #'other))))
  (should (equal (helheim-setup-test--body
                  '(setup foo (:bind :state normal "a" 'cmd)))
                 '((hel-keymap-set foo-mode-map :state 'normal "a" 'cmd))))
  (should (equal (helheim-setup-test--body
                  '(setup foo (:keymap (a-map b-map) (:unbind "a"))))
                 '((hel-keymap-set a-map "a" nil)
                   (hel-keymap-set b-map "a" nil))))
  (should (equal (helheim-setup-test--body
                  '(setup foo (:global-bind :state '(normal motion) "a" 'cmd)))
                 '((hel-keymap-global-set :state '(normal motion) "a" 'cmd)))))

(ert-deftest helheim-setup-bind-rejects-unknown-options ()
  (dolist (keyword '(:bind :unbind :global-bind :global-unbind))
    (let ((message (helheim-setup-test--error
                    `(setup foo (,keyword :stat normal "a" 'cmd)))))
      (should (string-match-p (format "`%s': unknown option :stat (expected :state)"
                                      keyword)
                              message)))))

(provide 'helheim-setup-test)
;;; helheim-setup-test.el ends here
