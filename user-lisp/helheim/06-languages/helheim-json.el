;;; helheim-json.el               -*- lexical-binding: t; no-byte-compile: t -*-

(defun helheim-json-auto-mode ()
  "Use the JSON tree-sitter mode when its grammar is ready for this buffer."
  (require 'treesit)
  (if (and (or (not (boundp 'treesit-enabled-modes))
               (eq treesit-enabled-modes t)
               (memq 'json-ts-mode treesit-enabled-modes))
           (treesit-ready-p 'json t))
      (json-ts-mode)
    (json-mode)))

(with-eval-after-load 'eglot
  ;; vscode-json-language-server disables validation when its configuration
  ;; omits json.validate.enable. Eglot calls this default in the server's
  ;; project and major mode; a project's directory-local setting overrides it.
  (unless (default-value 'eglot-workspace-configuration)
    (setq-default eglot-workspace-configuration
                  (lambda (_server)
                    (when (derived-mode-p 'json-mode 'js-json-mode 'json-ts-mode)
                      '(:json (:validate (:enable t))))))))

(setup json-mode
  (:install t)
  (:mode ("\\.js\\(?:on\\|[hl]int\\(?:rc\\)?\\)\\'" . json-mode))
  (:hook json-mode-hook helheim-lsp)
  (:after-load
    ;; json-mode uses the JavaScript editor, but its files need the JSON
    ;; server even when Eglot already has a JavaScript server in the project.
    ;; json-ts-mode also declares json-mode as a parent on Emacs 31/32.
    (with-eval-after-load 'helheim-eglot
      (derived-mode-set-parent 'json-mode 'prog-mode))
    (:keymap json-mode-map
      (:bind :state normal
        "," (define-keymap
              "p" '("Copy path" . json-mode-show-path)
              "t" 'json-toggle-boolean
              "d" 'json-mode-kill-path
              "x" 'json-nullify-sexp
              "+" 'json-increment-number-at-point
              "-" 'json-decrement-number-at-point
              "f" 'json-mode-beautify)))))

(setup json-ts-mode
  (:when (treesit-available-p))
  (:treesit json "https://github.com/tree-sitter/tree-sitter-json")
  (:hook json-ts-mode-hook helheim-lsp)
  ;; Emacs remaps its own js-json-mode. Our json-mode package also handles
  ;; .jshintrc and provides a working editor when the grammar is missing.
  (add-to-list 'major-mode-remap-defaults '(json-mode . helheim-json-auto-mode)))

;;; .
(provide 'helheim-json)
;;; helheim-json.el ends here
