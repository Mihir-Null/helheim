;;; helheim-python.el             -*- lexical-binding: t; no-byte-compile: t -*-

;; A language server for Python, one of:
;; (executable-find "basedpyright-langserver")
;; (executable-find "pyright-langserver")
;; (executable-find "pylsp")
;; Eglot and lsp-mode pick whichever they find.

(setup python
  (:hook python-base-mode-hook helheim-lsp))

;;; .
(provide 'helheim-python)
;;; helheim-python.el ends here
