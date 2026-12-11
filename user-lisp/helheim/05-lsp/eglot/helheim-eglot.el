;;; helheim-eglot.el --- Built-in language server client -*- lexical-binding: t; no-byte-compile: t -*-

;;; Options

(defgroup helheim-eglot nil
  "Helheim's setup of Eglot and Flymake."
  :group 'helheim
  :prefix "helheim-eglot-")

(defcustom helheim-eglot-missing-server 'once
  "What happens when a file's language server program is not installed.
`once'    say so in the echo area, once per major mode and program;
`silent'  open the file without a server and say nothing;
`warn'    let Eglot try to start the program, which fails with a warning
          for every file."
  :type '(choice (const :tag "One message per mode" once)
                 (const :tag "Say nothing" silent)
                 (const :tag "Eglot's warning for every file" warn))
  :group 'helheim-eglot)

(defcustom helheim-eglot-disabled-modes nil
  "Major modes in which `helheim-eglot-ensure' starts no language server.
A mode also covers the modes derived from it.  \\[eglot] still works
there."
  :type '(repeat (symbol :tag "Major mode"))
  :group 'helheim-eglot)

(defcustom helheim-eglot-start-key-excluded-modes '(org-mode)
  "Major modes in which \\`C-c l RET' does not offer to start a server.
The key lives in `text-mode-map', which Org inherits, and Org has its own
menu on \\`C-c l'.  A mode also covers the modes derived from it."
  :type '(repeat (symbol :tag "Major mode"))
  :group 'helheim-eglot)

;;; Start a server only when it is installed

(defvar helheim-eglot--reported nil
  "Missing servers already reported, as (MAJOR-MODE . PROGRAM) pairs.")

(defun helheim-eglot--missing-program (contact)
  "Return what makes CONTACT unusable, or nil when Eglot can try it.
CONTACT is the fourth element of the value of `eglot--guess-contact'.
The value is the name of a program that is not in variable `exec-path',
or t when Eglot knows no server for the buffer."
  (cond ((null contact) t)
        ((functionp contact) nil)
        ((and (stringp (car contact))
              ;; ("host" 1234) is a network address, not a program.
              (or (null (cdr contact)) (stringp (cadr contact))
                  (keywordp (cadr contact)))
              (not (file-name-absolute-p (car contact)))
              (not (executable-find (car contact) t)))
         (car contact))))

(defun helheim-eglot--report-missing (missing)
  "Tell the user once that this buffer gets no server because of MISSING.
MISSING is the name of a program that is not installed, a list
\(error MESSAGE) with what Eglot said when it looked for the server (for
example that none of several alternatives is installed), or t when no
server is configured for the mode."
  (let ((key (cons major-mode missing))
        (retry (substitute-command-keys " (\\[eglot] retries)")))
    (when (and (eq helheim-eglot-missing-server 'once)
               (not (member key helheim-eglot--reported)))
      (push key helheim-eglot--reported)
      (pcase missing
        ((pred stringp)
         (message "No language server for %s: `%s' is not installed%s"
                  major-mode missing retry))
        (`(error ,text)
         (message "No language server for %s: %s%s" major-mode text retry))
        (_ (message "No language server is configured for %s" major-mode))))))

(defun helheim-eglot--maybe-connect ()
  "Connect this buffer to its language server if the program exists.
Runs once from `post-command-hook', like the function `eglot-ensure'
adds, so the project environment is already in place."
  (remove-hook 'post-command-hook #'helheim-eglot--maybe-connect t)
  (unless (eglot-managed-p)
    (let* ((failure nil)
           ;; A server given as `eglot-alternatives' signals an error
           ;; here when none of the programs is installed.
           (guess (condition-case err
                      (eglot--guess-contact)
                    (error (setq failure (list 'error
                                               (error-message-string err)))
                           nil)))
           (missing (or failure
                        (helheim-eglot--missing-program (nth 3 guess)))))
      (if missing
          (helheim-eglot--report-missing missing)
        (condition-case-unless-debug err
            (apply #'eglot--connect guess)
          (error (display-warning 'eglot (error-message-string err)
                                  :warning)))))))

(defun helheim-eglot-ensure ()
  "Start Eglot for this file unless its language server is not installed.
Use it in major mode hooks in place of `eglot-ensure', which warns for
every file whose server program is missing.  See
`helheim-eglot-missing-server' and `helheim-eglot-disabled-modes'."
  (when (and buffer-file-name
             (not (apply #'derived-mode-p helheim-eglot-disabled-modes)))
    (require 'eglot)
    (if (or (eq helheim-eglot-missing-server 'warn)
            ;; These two are internal to Eglot; without them fall back
            ;; to its own function.
            (not (fboundp 'eglot--guess-contact))
            (not (fboundp 'eglot--connect)))
        (eglot-ensure)
      (add-hook 'post-command-hook #'helheim-eglot--maybe-connect 'append t))))

;;; Config

(defun helheim-eglot--start-key-filter (command)
  "Return COMMAND unless the mode is in `helheim-eglot-start-key-excluded-modes'."
  (unless (apply #'derived-mode-p helheim-eglot-start-key-excluded-modes)
    command))

(setup eglot
  ;; A named prefix, so which-key shows "LSP" before a server is connected.
  ;; Eglot's own map below adds the server commands to the same prefix.
  (:keymap (prog-mode-map text-mode-map)
    (:bind "C-c l" (cons "LSP"
                         (define-keymap
                           "RET" '(menu-item "start server" eglot
                                             :filter helheim-eglot--start-key-filter)))))
  (:after-load
    (:setopt eglot-sync-connect 0
             eglot-autoshutdown t
             eglot-confirm-server-edits '((t . maybe-diff))
             eglot-code-action-indications '(eldoc-hint)
             eglot-extend-to-xref t)
    (unless init-file-debug
      (:setopt eglot-events-buffer-config '(:size 0 :format full)))
    ;; Eglot activates Flymake, Xref, completion at point and ElDoc in
    ;; managed buffers. Put their keys in the same map as server commands.
    (:keymap eglot-mode-map
      (:bind :state normal
        "<f2>" 'eglot-rename
        "K"    'eldoc-doc-buffer
        "M"    'eldoc-doc-buffer
        "g d"  '("definition" . xref-find-definitions)
        "g r"  '("references" . xref-find-references)
        "g D"  '("declaration" . eglot-find-declaration)
        "g t"  '("type definition" . eglot-find-typeDefinition)
        "g i"  '("implementations" . eglot-find-implementation))
      (:bind
        "C-c t h" 'eglot-inlay-hints-mode
        "C-c t s" 'eglot-semantic-tokens-mode
        "C-c l" (cons "LSP"
                      (define-keymap
                        "RET" '("reconnect" . eglot-reconnect)
                        "Q"   '("shut down" . eglot-shutdown)
                        "r"   '("rename" . eglot-rename)
                        "f"   '("format" . eglot-format)
                        "="   '("format" . eglot-format)
                        "a"   '("code actions" . eglot-code-actions)
                        "o"   '("organize imports" . eglot-code-action-organize-imports)
                        "q"   '("quick fix" . eglot-code-action-quickfix)
                        "e"   '("extract" . eglot-code-action-extract)
                        "i"   '("inline" . eglot-code-action-inline)
                        "R"   '("rewrite" . eglot-code-action-rewrite)
                        "t"   '("type hierarchy" . eglot-show-type-hierarchy)
                        "c"   '("call hierarchy" . eglot-show-call-hierarchy)
                        "s"   '("workspace symbols" . xref-find-apropos)))))))

(setup flymake
  (:after-load
    (:keymap flymake-mode-map
      (:bind :state normal
        "] d" '("next diagnostic" . flymake-goto-next-error)
        "[ d" '("previous diagnostic" . flymake-goto-prev-error))
      ;; The "diagnostic" group has the same keys in the Flycheck profile.
      (:bind
        "C-c d d" '("buffer diagnostics" . flymake-show-buffer-diagnostics)
        "C-c d D" '("project diagnostics" . flymake-show-project-diagnostics)
        "C-c d n" '("next diagnostic" . flymake-goto-next-error)
        "C-c d p" '("previous diagnostic" . flymake-goto-prev-error)
        "C-c d c" '("start checking" . flymake-start)
        "C-c d s" '("running checkers" . flymake-running-backends)
        "C-c d ?" '("disabled checkers" . flymake-disabled-backends)
        "C-c d l" '("Flymake log" . flymake-switch-to-log-buffer)
        "C-c l d" '("buffer diagnostics" . flymake-show-buffer-diagnostics)
        "C-c l D" '("project diagnostics" . flymake-show-project-diagnostics)))))

(provide 'helheim-eglot)
;;; helheim-eglot.el ends here
