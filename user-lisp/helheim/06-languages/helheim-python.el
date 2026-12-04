;;; helheim-python.el             -*- lexical-binding: t; no-byte-compile: t -*-

;; A language server for Python, one of:
;; (executable-find "basedpyright-langserver")
;; (executable-find "pyright-langserver")
;; (executable-find "pylsp")
;; Eglot and lsp-mode pick whichever they find.

(defun helheim-python-lsp ()
  "Start a language server, in buffers that visit a file.
emacs-jupyter also turns on `python-mode' in the hidden buffers of a
Python REPL; a server there only follows the kernel around."
  (when buffer-file-name
    (helheim-lsp)))

(setup python
  (:hook python-base-mode-hook helheim-python-lsp))

;;; .
(provide 'helheim-python)
;;; helheim-python.el ends here
