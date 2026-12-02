;;; helheim-jupyter-test.el -*- lexical-binding: t -*-
;;; Commentary:
;;
;; ERT tests for user-lisp/helheim/jupyter/.  Needs `jupyter' (and its
;; dependencies) on the load path; see test/README.org.  The kernel tests
;; skip themselves without a `jupyter' executable, an ipykernel and the
;; ZeroMQ module.
;;
;;; Code:

(require 'ert)
(require 'org)
;; Org's development branch reads `org-archive-tag' while folding without
;; loading org-archive; an init.el gets it through `org-modules'.
(require 'org-archive)
(require 'ob-jupyter)
(require 'helheim-jupyter-lib)

(org-babel-do-load-languages 'org-babel-load-languages
                             '((python . t) (jupyter . t)))

(defun helheim-jupyter-test--kernel-p ()
  "Return non-nil when a local Python kernel can be started."
  (and (executable-find "jupyter")
       (require 'zmq nil t)
       (ignore-errors (zmq-load) t)
       (ignore-errors (jupyter-guess-kernelspec "python"))))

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

;;; Kernel round trip

(ert-deftest helheim-jupyter-test-babel-session-state ()
  "A Jupyter session keeps state between blocks, and the hook runs."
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
      (let ((org-babel-after-execute-hook
             (list (lambda () (cl-incf hook-ran)))))
        (org-babel-execute-buffer))
      (should (search-forward ": 42" nil t))
      (should (>= hook-ran 2))
      (jupyter-repl-shutdown-kernel
       (with-current-buffer
           (seq-find (lambda (b) (string-match-p "helheim-test" (buffer-name b)))
                     (buffer-list))
         jupyter-current-client)))))

;;; helheim-jupyter-test.el ends here
