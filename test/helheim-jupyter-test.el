;;; helheim-jupyter-test.el -*- lexical-binding: t -*-
;;; Commentary:
;;
;; ERT tests for user-lisp/helheim/jupyter/.  Needs `jupyter' (and its
;; dependencies) on the load path; see test/README.org.  The kernel test
;; skips itself without a `jupyter' executable, an ipykernel and an
;; already built ZeroMQ module; the other tests need none of them.
;;
;;; Code:

(require 'ert)
(require 'cl-lib)
(require 'subr-x)
(require 'org)
;; Org's development branch reads `org-archive-tag' while folding without
;; loading org-archive; an init.el gets it through `org-modules'.
(require 'org-archive)
(require 'ob-jupyter)
(require 'helheim-jupyter-lib)

(org-babel-do-load-languages 'org-babel-load-languages
                             '((python . t) (jupyter . t)))
;; As the module does: no kernelspec lookup from `org-mode-hook' without a
;; `jupyter' program.  ob-jupyter's own hook signals then, under ERT.
(remove-hook 'org-mode-hook #'org-babel-jupyter-make-local-aliases)
(add-hook 'org-mode-hook #'+jupyter-org-make-local-aliases-h 10)

(defun helheim-jupyter-test--zmq-module-p ()
  "Return non-nil when the ZeroMQ module is loaded or built.
Unlike `zmq-load', never downloads or builds it."
  (or (featurep 'zmq-core)
      (when-let* ((module-file-suffix)
                  (zmq (locate-library "zmq")))
        (file-exists-p (expand-file-name (concat "emacs-zmq" module-file-suffix)
                                         (file-name-directory zmq))))))

(defun helheim-jupyter-test--kernel-p ()
  "Return non-nil when a local Python kernel can be started."
  (and (executable-find "jupyter")
       (helheim-jupyter-test--zmq-module-p)
       (ignore-errors (jupyter-guess-kernelspec "python"))))

(defun helheim-jupyter-test--kill-session (session)
  "Shut down the kernels of the Babel SESSION and kill their REPL buffers."
  (dolist (client (hash-table-values org-babel-jupyter-session-clients))
    (when-let* ((buffer (slot-value client 'buffer))
                ((buffer-live-p buffer))
                ((string-match-p (regexp-quote session) (buffer-name buffer))))
      ;; The REPL's kill query offers to shut the kernel down: accept.
      (cl-letf (((symbol-function 'y-or-n-p) #'always))
        (kill-buffer buffer)))))

(defmacro helheim-jupyter-test--with-org (text &rest body)
  "Run BODY in an Org buffer holding TEXT, point at its start."
  (declare (indent 1))
  `(with-temp-buffer
     (insert ,text)
     (org-mode)
     (goto-char (point-min))
     ,@body))

(defun helheim-jupyter-test--previewed-regions (thunk)
  "Call THUNK and return the regions it asked Org to preview."
  (let (calls)
    (cl-letf (((symbol-function 'org-link-preview-region)
               (lambda (_include _refresh beg end) (push (list beg end) calls)))
              ((symbol-function 'org-display-inline-images)
               (lambda (_include _refresh beg end) (push (list beg end) calls))))
      (funcall thunk))
    calls))

;;; Image hook

(ert-deftest helheim-jupyter-test-images-ignore-other-languages ()
  "The image hook leaves results of non-Jupyter blocks alone."
  (helheim-jupyter-test--with-org "\
#+begin_src python
1
#+end_src

#+RESULTS:
: 1
"
    (should-not (helheim-jupyter-test--previewed-regions
                 #'+jupyter-org-show-result-images-h))))

(ert-deftest helheim-jupyter-test-images-ignore-blocks-without-results ()
  (helheim-jupyter-test--with-org "\
#+begin_src jupyter-python :session t
1
#+end_src
"
    (should-not (helheim-jupyter-test--previewed-regions
                 #'+jupyter-org-show-result-images-h))))

(ert-deftest helheim-jupyter-test-images-preview-jupyter-results ()
  "Only the results of the block at point are previewed."
  (helheim-jupyter-test--with-org "\
#+begin_src jupyter-python :session t
plot()
#+end_src

#+RESULTS:
[[file:./.ob-jupyter/abc.png]]

* After
[[file:other.png]]
"
    (let ((regions (helheim-jupyter-test--previewed-regions
                    #'+jupyter-org-show-result-images-h)))
      (should (= (length regions) 1))
      (pcase-let ((`((,beg ,end)) regions))
        (should (string-match-p
                 "\\`#\\+RESULTS:\n\\[\\[file:\\./\\.ob-jupyter/abc\\.png\\]\\]"
                 (buffer-substring-no-properties beg end)))
        (should-not (string-match-p "other\\.png"
                                    (buffer-substring-no-properties beg end)))))))

;; An inline block's result is a macro on its line: the next line is not
;; part of it.
(ert-deftest helheim-jupyter-test-images-ignore-inline-blocks ()
  (helheim-jupyter-test--with-org "\
Text src_jupyter-python[:session t]{plot()} {{{results(=1=)}}}
[[file:unrelated.png]]
"
    (search-forward "src_")
    (should-not (helheim-jupyter-test--previewed-regions
                 #'+jupyter-org-show-result-images-h))))

;;; Kernel round trip

(ert-deftest helheim-jupyter-test-babel-session-state ()
  "A Jupyter session keeps state between blocks, and the hooks run."
  (skip-unless (helheim-jupyter-test--kernel-p))
  (let ((org-confirm-babel-evaluate nil)
        (hook-ran 0))
    (helheim-jupyter-test--with-org "\
#+begin_src jupyter-python :session helheim-test :async no
x = 20
#+end_src

#+begin_src jupyter-python :session helheim-test :async no
x + 22
#+end_src
"
      ;; The module's image hook, plus a counter, on top of the global hook.
      (add-hook 'org-babel-after-execute-hook
                #'+jupyter-org-show-result-images-h nil t)
      (add-hook 'org-babel-after-execute-hook
                (lambda () (cl-incf hook-ran)) 90 t)
      (unwind-protect
          (progn
            (org-babel-execute-buffer)
            (should (search-forward ": 42" nil t))
            (should (>= hook-ran 2)))
        (helheim-jupyter-test--kill-session "helheim-test")))))

;;; helheim-jupyter-test.el ends here
