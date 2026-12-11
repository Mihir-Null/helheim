;;; helheim-eglot-test.el --- Built-in language client bindings -*- lexical-binding: t; -*-

(require 'ert)
(require 'ert-x)
(require 'hel)
(require 'helheim-setup)
(require 'cl-lib)
(defvar helheim-package-manager)
(defvar helheim-eglot-missing-server)
(defvar helheim-eglot-disabled-modes)
(defvar helheim-eglot-start-key-excluded-modes)
(defvar helheim-eglot--reported)
(defvar eglot-server-programs)
(defvar eglot-mode-map)
(defvar helheim-elisp-flymake)
(defvar helheim-elisp-flymake-checkdoc)
(defvar flymake-diagnostic-functions)
(defvar flymake-mode)
(declare-function helheim-eglot--maybe-connect "helheim-eglot")
(declare-function flymake-start "flymake")
(declare-function flymake-goto-next-error "flymake")
(declare-function flymake-goto-prev-error "flymake")
(declare-function flymake-show-buffer-diagnostics "flymake")
(declare-function flymake-show-project-diagnostics "flymake")
(declare-function helheim-eglot-ensure "helheim-eglot")
(declare-function helheim-eglot--missing-program "helheim-eglot")

(ert-deftest helheim-eglot-start-and-managed-command-maps ()
  (let ((already-loaded (featurep 'eglot)))
    (require 'helheim-eglot)
    (should (eq already-loaded (featurep 'eglot))))
  (dolist (mode '(prog-mode text-mode))
    (with-temp-buffer
      (funcall mode)
      (should (eq (key-binding (kbd "C-c l RET")) 'eglot))
      (should-not (bound-and-true-p flymake-mode))))
  (require 'eglot)
  (let ((menu (keymap-lookup eglot-mode-map "C-c l")))
    (dolist (key '("RET" "Q" "r" "f" "=" "a" "o" "q" "e" "i" "R" "t" "c" "s"))
      (should (commandp (keymap-lookup menu key))))
    (should (eq (keymap-lookup menu "R") 'eglot-code-action-rewrite))))

(ert-deftest helheim-eglot-elisp-file-diagnostics ()
  (require 'helheim-eglot)
  (require 'highlight-defined) ; Installed mode autoloads are absent in batch.
  (let ((helheim-package-manager nil))
    (require 'helheim-emacs-lisp))
  (with-temp-buffer
    (lisp-interaction-mode)
    (should-not (bound-and-true-p flymake-mode)))
  (ert-with-temp-file file :suffix ".el"
    :text ";;; -*- lexical-binding: t; -*-\n(defun fixture ()\n  \"bad doc\"\n  t)\n"
    :buffer buffer
    (with-current-buffer buffer
      (let ((trusted-content (list (abbreviate-file-name file))))
        (normal-mode) ; ert-with-temp-file visits its fixture literally.
        (should flymake-mode)
        (should (memq #'elisp-flymake-byte-compile flymake-diagnostic-functions))
        (should (memq #'elisp-flymake-checkdoc flymake-diagnostic-functions))
        (setq-local flymake-diagnostic-functions '(elisp-flymake-checkdoc))
        (flymake-start))
      (should (flymake-diagnostics))
      (hel-local-mode 1)
      (hel-normal-state)
      (should (eq (key-binding (kbd "] d")) #'flymake-goto-next-error))
      (should (eq (key-binding (kbd "[ d")) #'flymake-goto-prev-error))
      (should (eq (key-binding (kbd "C-c l d")) #'flymake-show-buffer-diagnostics))
      (should (eq (key-binding (kbd "C-c l D")) #'flymake-show-project-diagnostics))
      ;; The "diagnostic" group is not empty in the Flymake profile.
      (pcase-dolist (`(,key . ,command)
                     '(("C-c d d" . flymake-show-buffer-diagnostics)
                       ("C-c d D" . flymake-show-project-diagnostics)
                       ("C-c d n" . flymake-goto-next-error)
                       ("C-c d p" . flymake-goto-prev-error)
                       ("C-c d c" . flymake-start)
                       ("C-c d s" . flymake-running-backends)))
        (should (eq (key-binding (kbd key)) command))
        (should (commandp command)))
      (goto-char (point-max))
      (call-interactively (key-binding (kbd "[ d")))
      (should (flymake-diagnostics (point))))))

(ert-deftest helheim-eglot-elisp-flymake-options ()
  (require 'helheim-eglot)
  (require 'highlight-defined)
  (let ((helheim-package-manager nil))
    (require 'helheim-emacs-lisp))
  (cl-flet ((visit (text)
              ;; Return (FLYMAKE-ON . CHECKDOC-ON) for a file holding TEXT.
              (ert-with-temp-file file :suffix ".el" :text text :buffer buffer
                (with-current-buffer buffer
                  (let ((trusted-content (list (abbreviate-file-name file)))
                        (enable-local-variables :all))
                    (normal-mode))
                  (cons (bound-and-true-p flymake-mode)
                        (and (memq #'elisp-flymake-checkdoc
                                   flymake-diagnostic-functions)
                             t))))))
    (let ((helheim-elisp-flymake 'auto)
          (helheim-elisp-flymake-checkdoc t))
      (should (equal (visit ";;; -*- lexical-binding: t; -*-\n") '(t . t)))
      ;; A file can opt out of Checkdoc.
      (should (equal (visit (concat ";;; -*- lexical-binding: t; "
                                    "helheim-elisp-flymake-checkdoc: nil -*-\n"))
                     '(t . nil))))
    (let ((helheim-elisp-flymake 'auto)
          (helheim-elisp-flymake-checkdoc nil))
      (should (equal (visit ";;; -*- lexical-binding: t; -*-\n") '(t . nil))))
    (let ((helheim-elisp-flymake nil))
      (should-not (car (visit ";;; -*- lexical-binding: t; -*-\n"))))
    ;; `auto' follows the Eglot module; t does not need it.
    (cl-letf (((symbol-value 'features) (remq 'helheim-eglot features)))
      (let ((helheim-elisp-flymake 'auto))
        (should-not (car (visit ";;; -*- lexical-binding: t; -*-\n"))))
      (let ((helheim-elisp-flymake t))
        (should (car (visit ";;; -*- lexical-binding: t; -*-\n")))))))

(define-derived-mode helheim-eglot-test-org-mode text-mode "Test"
  "Stand-in for Org: a text mode with its own menu on \\`C-c l'.")

(ert-deftest helheim-eglot-start-key-is-named-and-stays-out-of-org ()
  (require 'helheim-eglot)
  (keymap-set helheim-eglot-test-org-mode-map "C-c l"
              (cons "links" (define-keymap "l" #'ignore)))
  (dolist (map (list prog-mode-map text-mode-map))
    ;; which-key reads the name of a prefix from this cons.
    (should (equal (cadr (assq ?l (lookup-key map (kbd "C-c")))) "LSP")))
  (let ((helheim-eglot-start-key-excluded-modes '(helheim-eglot-test-org-mode)))
    (with-temp-buffer
      (helheim-eglot-test-org-mode)
      (should (eq (key-binding (kbd "C-c l l")) #'ignore))
      (should-not (key-binding (kbd "C-c l RET"))))
    (with-temp-buffer
      (text-mode)
      (should (eq (key-binding (kbd "C-c l RET")) 'eglot))))
  (let ((helheim-eglot-start-key-excluded-modes nil))
    (with-temp-buffer
      (helheim-eglot-test-org-mode)
      (should (eq (key-binding (kbd "C-c l RET")) 'eglot)))))

(defmacro helheim-eglot-test--with-server (program &rest body)
  "Run BODY in a file buffer whose language server is PROGRAM.
BODY sees `connected', the list of contacts Eglot was asked to start."
  (declare (indent 1))
  `(let ((eglot-server-programs (and ,program `((text-mode ,,program "--stdio"))))
         (helheim-eglot--reported nil)
         (inhibit-message t)
         (connected nil))
     (cl-letf (((symbol-function 'eglot--connect)
                (lambda (_modes _project _class contact _ids)
                  (push contact connected))))
       (ert-with-temp-file file
         :suffix ".txt"
         (with-temp-buffer
           (setq buffer-file-name file)
           (text-mode)
           (unwind-protect (progn ,@body)
             (setq buffer-file-name nil)))))))

(ert-deftest helheim-eglot-ensure-skips-a-server-that-is-not-installed ()
  (require 'helheim-eglot)
  (require 'eglot)
  ;; `helheim-eglot-ensure' rests on these two internal Eglot functions.
  (should (fboundp 'eglot--guess-contact))
  (should (fboundp 'eglot--connect))
  (let ((helheim-eglot-missing-server 'once)
        (helheim-eglot-disabled-modes nil))
    (helheim-eglot-test--with-server "helheim-no-such-language-server"
      (helheim-eglot-ensure)
      (should (memq #'helheim-eglot--maybe-connect post-command-hook))
      (ert-with-message-capture messages
        (run-hooks 'post-command-hook)
        (should (string-match-p "helheim-no-such-language-server. is not installed"
                                messages)))
      (should-not connected)
      ;; One shot, and one message per mode.
      (should-not (memq #'helheim-eglot--maybe-connect post-command-hook))
      (helheim-eglot-ensure)
      (ert-with-message-capture messages
        (run-hooks 'post-command-hook)
        (should (equal messages ""))))
    ;; No entry for the mode at all.
    (helheim-eglot-test--with-server nil
      (helheim-eglot-ensure)
      (ert-with-message-capture messages
        (run-hooks 'post-command-hook)
        (should (string-match-p "No language server is configured" messages)))
      (should-not connected))
    (let ((helheim-eglot-missing-server 'silent))
      (helheim-eglot-test--with-server "helheim-no-such-language-server"
        (helheim-eglot-ensure)
        (ert-with-message-capture messages
          (run-hooks 'post-command-hook)
          (should (equal messages "")))
        (should-not connected)))))

(ert-deftest helheim-eglot-ensure-names-missing-alternatives ()
  "A server given as `eglot-alternatives' signals an error when none of
the programs is installed.  The message must name them, not claim that
no server is configured."
  (require 'helheim-eglot)
  (require 'eglot)
  (let ((helheim-eglot-missing-server 'once)
        (helheim-eglot-disabled-modes nil))
    (helheim-eglot-test--with-server "unused"
      (let ((eglot-server-programs
             `((text-mode . ,(eglot-alternatives
                              '("helheim-no-such-a"
                                ("helheim-no-such-b" "--stdio")))))))
        (helheim-eglot-ensure)
        (ert-with-message-capture messages
          (run-hooks 'post-command-hook)
          (should (string-match-p
                   "No language server for text-mode: .*helheim-no-such-a.*helheim-no-such-b"
                   messages))
          (should-not (string-match-p "is configured" messages)))
        (should-not connected)
        ;; Once per mode here too.
        (helheim-eglot-ensure)
        (ert-with-message-capture messages
          (run-hooks 'post-command-hook)
          (should (equal messages "")))))))

(ert-deftest helheim-eglot-ensure-connects-to-an-installed-server ()
  (require 'helheim-eglot)
  (require 'eglot)
  (let ((program (file-name-nondirectory
                  (or (executable-find "sh") (ert-skip "No sh in PATH"))))
        (helheim-eglot-missing-server 'once)
        (helheim-eglot-disabled-modes nil))
    (helheim-eglot-test--with-server program
      (helheim-eglot-ensure)
      (run-hooks 'post-command-hook)
      (should (equal connected `((,program "--stdio")))))
    ;; A mode the user switched off, and a buffer without a file.
    (let ((helheim-eglot-disabled-modes '(text-mode)))
      (helheim-eglot-test--with-server program
        (helheim-eglot-ensure)
        (run-hooks 'post-command-hook)
        (should-not connected)))
    (helheim-eglot-test--with-server program
      (setq buffer-file-name nil)
      (helheim-eglot-ensure)
      (run-hooks 'post-command-hook)
      (should-not connected))))

(ert-deftest helheim-eglot-missing-program-knows-the-contact-shapes ()
  (require 'helheim-eglot)
  (should (eq (helheim-eglot--missing-program nil) t))
  (should (equal (helheim-eglot--missing-program '("helheim-no-such-server"))
                 "helheim-no-such-server"))
  (should (equal (helheim-eglot--missing-program
                  '("helheim-no-such-server" :initializationOptions (:a 1)))
                 "helheim-no-such-server"))
  ;; A network address, an absolute path and a function are left to Eglot.
  (should-not (helheim-eglot--missing-program '("localhost" 7777)))
  (should-not (helheim-eglot--missing-program '("/no/such/dir/server")))
  (should-not (helheim-eglot--missing-program #'ignore)))

;;; helheim-eglot-test.el ends here
