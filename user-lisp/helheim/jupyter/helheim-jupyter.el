;;; helheim-jupyter.el             -*- lexical-binding: t; no-byte-compile: t -*-
;;; Commentary:
;;
;; Jupyter kernels in Emacs through emacs-jupyter: REPLs, evaluation from
;; source buffers, and Jupyter-backed Org source blocks.
;;
;; Kernels talk to Emacs over ZeroMQ through the `zmq' native module, which is
;; installed as a dependency of `jupyter'.  On first use emacs-zmq offers to
;; download a prebuilt module, then to build it.  Without it, set
;; `jupyter-use-zmq' to nil and kernels are started through a running
;; `jupyter server' instead.
;;
;; Org source blocks are named `jupyter-LANG' (`jupyter-python', ...) and need
;; a `:session'.  Plain `python' blocks need ob-python, which this module
;; does not enable; to route them through Jupyter, see README.org.
;;
;;; Code:

(setup jupyter
  (:install t)
  (:global-bind
    "C-c o j" '("jupyter REPL" . jupyter-run-repl)
    "C-c o J" '("jupyter connect REPL" . jupyter-connect-repl))
  ;; Kernel and evaluation commands in buffers associated with a REPL,
  ;; under one prefix, like "C-c l" for Eglot.  The map lives in
  ;; `jupyter-repl': emacs-jupyter never loads the umbrella `jupyter'
  ;; feature, so `:after-load' would never fire.
  (with-eval-after-load 'jupyter-repl
    (:keymap jupyter-repl-interaction-mode-map
      (:bind
        "C-c j" (cons "jupyter"
                      (define-keymap
                        "j"   '("pop to REPL" . jupyter-repl-pop-to-buffer)
                        "e"   '("eval line or region" . jupyter-eval-line-or-region)
                        "f"   '("eval defun" . jupyter-eval-defun)
                        "b"   '("eval buffer" . jupyter-eval-buffer)
                        "l"   '("load file" . jupyter-load-file)
                        ":"   '("eval string" . jupyter-eval-string-command)
                        "c"   '("clear overlays" . jupyter-eval-remove-overlays)
                        "s"   '("scratch buffer" . jupyter-repl-scratch-buffer)
                        "?"   '("inspect" . jupyter-inspect-at-point)
                        "i"   '("interrupt kernel" . jupyter-repl-interrupt-kernel)
                        "r"   '("restart kernel" . jupyter-repl-restart-kernel)
                        "Q"   '("shutdown kernel" . jupyter-repl-shutdown-kernel)
                        "RET" '("associate buffer" . jupyter-repl-associate-buffer)
                        ;; "?" is taken by inspect, as in emacs-jupyter.
                        "m"   '("menu" . helheim-jupyter-menu))))))
  ;; LaTeX output in the REPL fails on Org 10 unless org-latex-preview is
  ;; loaded, see `+jupyter-load-org-latex-preview-a'.
  (advice-add 'jupyter-insert-latex :before #'+jupyter-load-org-latex-preview-a)
  ;; Org Babel.  Inside the `elpaca' body, so ob-jupyter is on the load path
  ;; when this runs: once Org loads, or right away if it already has.
  (with-eval-after-load 'org
    ;; `jupyter' goes last in `org-babel-load-languages'.  The `jupyter-LANG'
    ;; aliases, made from `org-mode-hook', copy LANG's `org-src-lang-modes'
    ;; and `org-babel-tangle-lang-exts' entries, so other languages should be
    ;; loaded by then.
    (org-babel-do-load-languages
     'org-babel-load-languages
     (append (assq-delete-all 'jupyter (copy-sequence org-babel-load-languages))
             '((jupyter . t))))
    ;; ob-jupyter runs `jupyter kernelspec list' from every new Org buffer,
    ;; and reports an error each time when there is no `jupyter' program.
    (remove-hook 'org-mode-hook #'org-babel-jupyter-make-local-aliases)
    (add-hook 'org-mode-hook #'+jupyter-org-make-local-aliases-h 10)
    ;; Plots and other image results are file links; show them as images.
    (add-hook 'org-babel-after-execute-hook #'+jupyter-org-show-result-images-h)
    ;; Results drawers (plots, mixed output) fail to print with Org 10.
    (advice-add 'jupyter-org-results-drawer :filter-return
                #'+jupyter-org-results-drawer-pre-blank-a)))

;;;; Cells

;; Start or attach a kernel from a `code-cells' buffer.  Cell eval then goes
;; to the kernel, see `code-cells-eval-region-commands'.
(setup code-cells
  (:after-load
    (:keymap code-cells-mode-map
      (:bind :state normal
        ", j" '("start kernel" . jupyter-run-repl)
        ", J" '("attach kernel" . jupyter-repl-associate-buffer)))))

;;; .
(provide 'helheim-jupyter)
;;; helheim-jupyter.el ends here
