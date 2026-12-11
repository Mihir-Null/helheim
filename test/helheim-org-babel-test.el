;;; helheim-org-babel-test.el --- Tests for helheim-org-babel -*- lexical-binding: t -*-
;;; Commentary:
;;
;; Run from the repository root:
;;
;;   bash test/run-ert.sh helheim-org-babel
;;
;; Loads user-lisp/helheim/org-mode/helheim-org-babel/helheim-org-babel.el
;; as init.el does, through freshly generated autoloads, with nothing
;; installed (`helheim-package-manager' nil): Org and ob-async come from
;; the load path.  No test runs a block or starts a process.
;;
;;; Code:

(require 'ert)
(require 'cl-lib)
(require 'hel)
(require 'helheim-setup)

(defvar helheim-package-manager)
(defvar org-babel-default-header-args)
(defvar org-babel-default-header-args:python)
(defvar org-babel-load-languages)
(defvar org-babel-pre-tangle-hook)
(defvar org-mode-map)
(defvar org-mode-hook)
(defvar org-confirm-babel-evaluate)
(defvar helheim-org-babel-map)
(defvar helheim-org-babel-noweb)
(defvar helheim-org-babel-cache)
(defvar helheim-org-babel-async)
(defvar helheim-org-babel-tangle-on-save)
(defvar +org-babel-missing-languages)
(defvar org-babel-default-header-args:testlang)
(defvar ob-async-no-async-languages-alist)
(defvar org-babel-current-src-block-location)
(declare-function org-babel-get-src-block-info "ob-core")
(declare-function helheim-org-babel-load-language "helheim-org-babel-lib")
(declare-function +org-babel-tangle-target-p "helheim-org-babel-lib")
(declare-function +org-babel-use-ob-async-p "helheim-org-babel-lib")
(declare-function +org-babel-ob-async-a "helheim-org-babel-lib")
(declare-function +org-babel-library "helheim-org-babel-lib")
(declare-function +org-babel-set-session-defaults "helheim-org-babel-lib")
(declare-function +org-babel-tangle-on-save-h "helheim-org-babel-lib")
(declare-function helheim-org-babel-jump-to-org "helheim-org-babel-lib")

(defconst helheim-org-babel-test--modules
  (expand-file-name "../user-lisp/helheim/"
                    (file-name-directory (or load-file-name buffer-file-name)))
  "Directory of the Helheim modules.")

(defvar helheim-org-babel-test--load-error nil
  "The error signalled while the module was loading, if any.")

(condition-case err
    (let ((helheim-package-manager nil)
          (dir (make-temp-file "helheim-autoloads" t)))
      (let ((autoloads (expand-file-name "autoloads.el" dir))
            (inhibit-message t))
        (loaddefs-generate
         (list (expand-file-name "org-mode/helheim-org-babel"
                                 helheim-org-babel-test--modules))
         autoloads nil nil nil t)
        (add-to-list 'load-path dir)
        (load autoloads nil t))
      (load (expand-file-name "org-mode/helheim-org-babel/helheim-org-babel.el"
                              helheim-org-babel-test--modules)
            nil t)
      ;; As init.el: the module before helheim-org-keys binds ",".
      (load (expand-file-name "org-mode/helheim-org/helheim-org-keys.el"
                              helheim-org-babel-test--modules)
            nil t)
      (require 'org)
      (require 'org-archive)
      (require 'org-clock)
      (require 'ob-tangle))
  (error (setq helheim-org-babel-test--load-error err)))

(defun helheim-org-babel-test--ready ()
  "Fail the current test when the module did not load."
  (when helheim-org-babel-test--load-error
    (ert-fail (list "loading helheim-org-babel failed"
                    helheim-org-babel-test--load-error)))
  ;; Helpers that have no autoload cookie.
  (require 'helheim-org-babel-lib))

(defmacro helheim-org-babel-test--with-org (text &rest body)
  "Run BODY in a buffer visiting a temporary Org file holding TEXT.
The file is in a temporary directory, which is deleted afterwards and
bound to `dir'."
  (declare (indent 1))
  `(let* ((dir (make-temp-file "hob" t))
          (file (expand-file-name "notes.org" dir))
          (org-mode-hook nil)
          (find-file-hook nil))
     (with-temp-file file (insert ,text))
     (let ((buffer (find-file-noselect file)))
       (unwind-protect
           (with-current-buffer buffer
             (goto-char (point-min))
             ,@body)
         (with-current-buffer buffer (set-buffer-modified-p nil))
         (kill-buffer buffer)
         (delete-directory dir t)))))

(defun helheim-org-babel-test--params (search)
  "Return the header arguments of the block after the text SEARCH."
  (goto-char (point-min))
  (search-forward search)
  (nth 2 (org-babel-get-src-block-info)))

;;; Loading

(ert-deftest helheim-org-babel-loads ()
  (helheim-org-babel-test--ready)
  (should (featurep 'helheim-org-babel))
  (custom-load-symbol 'helheim-org-babel)
  (should (assq 'helheim-org-babel (get 'helheim 'custom-group))))

(ert-deftest helheim-org-babel-options-accept-their-defaults ()
  "Each option's :type accepts its own default value."
  (helheim-org-babel-test--ready)
  (require 'wid-edit)
  (dolist (option '(helheim-org-babel-noweb helheim-org-babel-cache
                    helheim-org-babel-session-languages helheim-org-babel-async
                    helheim-org-babel-async-excluded-languages
                    helheim-org-babel-language-libraries
                    helheim-org-babel-tangle-on-save
                    helheim-org-babel-tangle-comments))
    (let ((widget (widget-convert (get option 'custom-type))))
      (should (widget-apply widget :match (default-value option))))))

;;; Header arguments

(ert-deftest helheim-org-babel-defaults ()
  "Blocks get noweb no-export, cache, link comments and mkdirp."
  (helheim-org-babel-test--ready)
  (helheim-org-babel-test--with-org
      "#+begin_src emacs-lisp\n(+ 1 2)\n#+end_src\n"
    (let ((params (helheim-org-babel-test--params "(+ 1")))
      (should (equal (alist-get :noweb params) "no-export"))
      (should (equal (alist-get :cache params) "yes"))
      (should (equal (alist-get :comments params) "link"))
      (should (equal (alist-get :mkdirp params) "yes")))))

(ert-deftest helheim-org-babel-defaults-read-options-at-use ()
  "A changed option applies to the next block, without reloading."
  (helheim-org-babel-test--ready)
  (helheim-org-babel-test--with-org
      "#+begin_src emacs-lisp\n(+ 1 2)\n#+end_src\n"
    (let ((helheim-org-babel-noweb "yes")
          (helheim-org-babel-cache nil))
      (let ((params (helheim-org-babel-test--params "(+ 1")))
        (should (equal (alist-get :noweb params) "yes"))
        (should (equal (alist-get :cache params) "no"))))))

(ert-deftest helheim-org-babel-block-arguments-win ()
  (helheim-org-babel-test--ready)
  (helheim-org-babel-test--with-org
      "#+begin_src emacs-lisp :noweb no :cache no\n(+ 1 2)\n#+end_src\n"
    (let ((params (helheim-org-babel-test--params "(+ 1")))
      (should (equal (alist-get :noweb params) "no"))
      (should (equal (alist-get :cache params) "no")))))

(ert-deftest helheim-org-babel-session-languages ()
  "Python blocks get a session per file, async and no cache."
  (helheim-org-babel-test--ready)
  (helheim-org-babel-test--with-org
      "#+begin_src python\nx = 1\n#+end_src\n"
    (let ((params (helheim-org-babel-test--params "x = 1")))
      (should (equal (alist-get :session params) "python:notes.org"))
      (should (equal (alist-get :async params) "yes"))
      (should (equal (alist-get :cache params) "no")))))

(ert-deftest helheim-org-babel-session-defaults-keep-user-values ()
  (helheim-org-babel-test--ready)
  (let ((org-babel-default-header-args:testlang '((:session . "mine"))))
    (+org-babel-set-session-defaults "testlang")
    (should (equal (alist-get :session org-babel-default-header-args:testlang)
                   "mine"))
    (should (equal (alist-get :async org-babel-default-header-args:testlang)
                   "yes"))))

;;; Languages on demand

(ert-deftest helheim-org-babel-library-names ()
  (helheim-org-babel-test--ready)
  (should (eq (+org-babel-library "sh") 'shell))
  (should (eq (+org-babel-library "elisp") 'emacs-lisp))
  (should (eq (+org-babel-library "python") 'python)))

(ert-deftest helheim-org-babel-loads-language-on-use ()
  "Reading a block loads its library and records the language."
  (helheim-org-babel-test--ready)
  (helheim-org-babel-test--with-org
      "#+begin_src sh\necho hi\n#+end_src\n"
    (let ((org-babel-load-languages (copy-alist org-babel-load-languages)))
      (helheim-org-babel-test--params "echo")
      (should (featurep 'ob-shell))
      (should (assq 'shell org-babel-load-languages)))))

(ert-deftest helheim-org-babel-load-language-limits ()
  "Jupyter blocks are left alone; a language with no library is nil."
  (helheim-org-babel-test--ready)
  (let ((+org-babel-missing-languages nil))
    (should-not (helheim-org-babel-load-language "jupyter-python"))
    (should-not (helheim-org-babel-load-language "no-such-language"))
    (should (member "no-such-language" +org-babel-missing-languages))
    (should-not (helheim-org-babel-load-language nil))))

(ert-deftest helheim-org-babel-jupyter-stays-last ()
  "A language loaded on demand goes in front of `jupyter'."
  (helheim-org-babel-test--ready)
  (let ((org-babel-load-languages '((emacs-lisp . t) (jupyter . t))))
    (helheim-org-babel-load-language "python")
    (should (eq (car (car (last org-babel-load-languages))) 'jupyter))))

;;; Tangling

(ert-deftest helheim-org-babel-tangle-target ()
  (helheim-org-babel-test--ready)
  (with-temp-buffer
    (insert "#+begin_src sh :tangle no\n#+end_src\n")
    (should-not (+org-babel-tangle-target-p))
    ;; A file name that starts with "no".
    (insert "#+begin_src sh :tangle notes.sh\n#+end_src\n")
    (should (+org-babel-tangle-target-p)))
  (with-temp-buffer
    (insert "#+PROPERTY: header-args :tangle yes\n")
    (should (+org-babel-tangle-target-p)))
  (with-temp-buffer
    (should-not (+org-babel-tangle-target-p))))

(ert-deftest helheim-org-babel-tangles-on-save ()
  "Saving writes the tangled file, with noweb references expanded."
  (helheim-org-babel-test--ready)
  (helheim-org-babel-test--with-org
      "#+name: greet\n#+begin_src sh\necho hi\n#+end_src\n\n#+begin_src sh :tangle out/run.sh\n<<greet>>\n#+end_src\n"
    (let ((helheim-org-babel-tangle-on-save t)
          (inhibit-message t))
      (+org-babel-tangle-on-save-h)
      (let ((out (expand-file-name "out/run.sh" dir)))
        (should (file-exists-p out))
        (with-temp-buffer
          (insert-file-contents out)
          (should (string-search "echo hi" (buffer-string)))
          (should-not (string-search "<<greet>>" (buffer-string)))
          ;; Link comments, for jumping back and detangling.
          (should (string-search "[[file:" (buffer-string))))))))

(ert-deftest helheim-org-babel-no-tangle-when-off ()
  (helheim-org-babel-test--ready)
  (helheim-org-babel-test--with-org
      "#+begin_src sh :tangle run.sh\necho hi\n#+end_src\n"
    (let ((helheim-org-babel-tangle-on-save nil))
      (+org-babel-tangle-on-save-h)
      (should-not (file-exists-p (expand-file-name "run.sh" dir))))))

(ert-deftest helheim-org-babel-tangle-error-is-a-message ()
  "A failed tangle names its source and does not signal from the save."
  (helheim-org-babel-test--ready)
  (helheim-org-babel-test--with-org
      "#+begin_src sh :tangle run.sh\necho hi\n#+end_src\n"
    (let ((helheim-org-babel-tangle-on-save t)
          (messages nil))
      (cl-letf (((symbol-function 'org-babel-tangle)
                 (lambda (&rest _) (error "Disk full")))
                ((symbol-function 'message)
                 (lambda (fmt &rest args) (push (apply #'format fmt args)
                                                messages))))
        (+org-babel-tangle-on-save-h))
      (should (string-match-p "helheim-org-babel: tangling notes.org.*Disk full"
                              (car messages))))))

;;; Async

(defun helheim-org-babel-test--info (lang &rest params)
  "Return block info of language LANG with header arguments PARAMS."
  (list lang "" params "" nil 1 nil))

(ert-deftest helheim-org-babel-ob-async-choice ()
  "Which blocks go to ob-async."
  (helheim-org-babel-test--ready)
  (cl-letf (((symbol-function 'featurep)
             (let ((orig (symbol-function 'featurep)))
               (lambda (f &rest r) (or (eq f 'ob-async) (apply orig f r))))))
    (let ((helheim-org-babel-async 'all)
          (org-babel-current-src-block-location nil))
      (should (+org-babel-use-ob-async-p
               (helheim-org-babel-test--info "C" '(:session . "none"))))
      (should-not (+org-babel-use-ob-async-p
                   (helheim-org-babel-test--info "python" '(:session . "py"))))
      (should-not (+org-babel-use-ob-async-p
                   (helheim-org-babel-test--info "emacs-lisp")))
      (should-not (+org-babel-use-ob-async-p
                   (helheim-org-babel-test--info "jupyter-python")))
      (should-not (+org-babel-use-ob-async-p
                   (helheim-org-babel-test--info "C" '(:async . "no"))))
      (let ((helheim-org-babel-async 'explicit))
        (should-not (+org-babel-use-ob-async-p
                     (helheim-org-babel-test--info "C")))
        (should (+org-babel-use-ob-async-p
                 (helheim-org-babel-test--info "C" '(:async . "yes")))))
      (let ((helheim-org-babel-async nil))
        (should-not (+org-babel-use-ob-async-p
                     (helheim-org-babel-test--info "C" '(:async . "yes")))))
      ;; Nested evaluation needs its result now.
      (let ((org-babel-current-src-block-location (point-marker)))
        (should-not (+org-babel-use-ob-async-p
                     (helheim-org-babel-test--info "C")))))))

(ert-deftest helheim-org-babel-ob-async-advice ()
  "ob-async gets `:async yes', or is bypassed for the language."
  (helheim-org-babel-test--ready)
  (let (seen)
    (cl-letf (((symbol-function '+org-babel-use-ob-async-p)
               (lambda (info) (equal (car info) "C"))))
      (+org-babel-ob-async-a
       (lambda (_arg info &rest _) (push (assq :async (nth 2 info)) seen))
       nil (helheim-org-babel-test--info "C"))
      (should (equal (car seen) '(:async . "yes")))
      (+org-babel-ob-async-a
       (lambda (&rest _) (push ob-async-no-async-languages-alist seen))
       nil (helheim-org-babel-test--info "python" '(:async . "yes")))
      (should (member "python" (car seen))))))

;;; Keys

(ert-deftest helheim-org-babel-keys ()
  (helheim-org-babel-test--ready)
  (require 'org-keys)
  (let ((normal (hel-get-nested-hel-keymap org-mode-map 'normal)))
    (should (eq (keymap-lookup normal ", b t") 'org-babel-tangle))
    (should (eq (keymap-lookup normal ", b e") 'org-babel-execute-src-block))
    ;; helheim-org-keys' own "," keys are still there.
    (should (eq (keymap-lookup normal ", e") 'org-export-dispatch)))
  (should (eq (keymap-lookup helheim-org-babel-map "t") 'org-babel-tangle))
  (should (eq (keymap-lookup helheim-org-babel-map "?") 'helheim-org-babel-menu))
  (should (eq (keymap-lookup global-map "C-c n o") 'helheim-org-babel-jump-to-org))
  (dolist (command '(helheim-org-babel-menu helheim-org-babel-jump-to-org
                     helheim-org-babel-detangle helheim-org-babel-tangle-block))
    (should (commandp command))))

(ert-deftest helheim-org-babel-jump-outside-tangled-code ()
  "Outside tangled code the error says what to do."
  (helheim-org-babel-test--ready)
  (with-temp-buffer
    (insert "echo hi\n")
    (should-error (helheim-org-babel-jump-to-org) :type 'user-error)))

;;; helheim-org-babel-test.el ends here
