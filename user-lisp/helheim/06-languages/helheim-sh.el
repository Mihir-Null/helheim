;;; helheim-sh.el                 -*- lexical-binding: t; no-byte-compile: t -*-

;; (executable-find "bash-language-server")
;; (executable-find "shellcheck")
;; (executable-find "shfmt")

;;; Options

(defgroup helheim-sh nil
  "Helheim's setup for shell scripts."
  :group 'helheim
  :prefix "helheim-sh-")

(defcustom helheim-sh-lsp-shells '(bash sh dash ksh)
  "Shell dialects for which a language server is started.
The values are those of `sh-shell'.  bash-language-server and ShellCheck
do not understand other dialects, zsh for one, and report correct code
as errors there.  t means every dialect."
  :type '(choice (const :tag "Every dialect" t)
                 (repeat (symbol :tag "Shell")))
  :group 'helheim-sh)

(defcustom helheim-sh-lsp-ignored-files "\\.env\\(?:\\.[^/]*\\)?\\'"
  "Regexp for names of shell files that get no language server, or nil.
The default covers dotenv files, which are lists of settings, often
secret ones, and not scripts."
  :type '(choice (const :tag "None" nil) regexp)
  :group 'helheim-sh)

(defun helheim-sh-lsp-p ()
  "Return non-nil if this shell buffer should get a language server."
  (and (or (eq helheim-sh-lsp-shells t)
           (memq (bound-and-true-p sh-shell) helheim-sh-lsp-shells))
       (not (and helheim-sh-lsp-ignored-files
                 buffer-file-name
                 (string-match-p helheim-sh-lsp-ignored-files
                                 buffer-file-name)))))

(defun helheim-sh-lsp ()
  "Start the language server for a shell script it can handle.
See `helheim-sh-lsp-shells' and `helheim-sh-lsp-ignored-files'."
  (when (helheim-sh-lsp-p)
    (helheim-lsp)))

;;; Config

(setup sh-script
  (:hook sh-base-mode-hook helheim-sh-lsp)
  (add-to-list 'auto-mode-alist  '("\\.\\(?:zunit\\|env\\)\\'" . sh-mode))
  (add-to-list 'auto-mode-alist  '("/bspwmrc\\'" . sh-mode))
  (add-to-list 'magic-mode-alist '("#compdef " . sh-mode)))

(with-eval-after-load 'eglot
  (add-to-list 'eglot-server-programs
               '(((sh-mode :language-id "shellscript")
                  (bash-ts-mode :language-id "shellscript"))
                 . ("bash-language-server" "start"))))

(setup bash-ts-mode
  (:when (treesit-available-p))
  (when (and (< emacs-major-version 31) (treesit-language-available-p 'bash))
    (add-to-list 'major-mode-remap-defaults '(sh-mode . bash-ts-mode)))
  (:treesit bash "https://github.com/tree-sitter/tree-sitter-bash"
    ;; :revision "v0.23.3"
    ))

(with-eval-after-load 'consult-imenu
  (setf (alist-get 'sh-mode consult-imenu-config)
        '( :toplevel "Function"
           :types ((?f "Function" font-lock-function-name-face)
                   (?v "Variable" font-lock-constant-face)))))

;;; .
(provide 'helheim-sh)
;;; helheim-sh.el ends here
