;;; helheim-org-quarto-test.el --- Tests for helheim-org-quarto -*- lexical-binding: t -*-
;;; Commentary:
;;
;; Run from the repository root:
;;
;;   bash test/run-ert.sh helheim-org-quarto
;;
;; Loads user-lisp/helheim/org-mode/helheim-org-quarto/helheim-org-quarto.el
;; as init.el does, through freshly generated autoloads, with nothing
;; installed (`helheim-package-manager' nil).  The export tests use the
;; real ox-quarto and are skipped when it is not on the load path.  No
;; test starts Quarto.
;;
;;; Code:

(require 'ert)
(require 'cl-lib)
(require 'hel)
(require 'helheim-setup)

(defvar helheim-package-manager)
(defvar org-mode-map)
(defvar org-mode-hook)
(defvar org-confirm-babel-evaluate)
(defvar org-export-show-temporary-export-buffer)
(defvar helheim-org-quarto-map)
(defvar helheim-org-quarto-frontmatter-defaults)
(defvar helheim-org-quarto-expand-noweb)
(defvar helheim-org-quarto-org-evaluates)
(defvar helheim-org-quarto-export-on-save)
(defvar helheim-org-quarto-test--ran nil)
(declare-function org-export-string-as "ox")
(declare-function +org-quarto-cell-language "helheim-org-quarto-lib")
(declare-function +org-quarto-src-block-filter "helheim-org-quarto-lib")
(declare-function +org-quarto-add-frontmatter "helheim-org-quarto-lib")
(declare-function +org-quarto-previewing-p "helheim-org-quarto-lib")
(declare-function +org-quarto-export-on-save-h "helheim-org-quarto-lib")
(declare-function helheim-org-quarto-check-program "helheim-org-quarto-lib")

(defconst helheim-org-quarto-test--modules
  (expand-file-name "../user-lisp/helheim/"
                    (file-name-directory (or load-file-name buffer-file-name)))
  "Directory of the Helheim modules.")

(defvar helheim-org-quarto-test--load-error nil
  "The error signalled while the module was loading, if any.")

(condition-case err
    (let ((helheim-package-manager nil)
          (dir (make-temp-file "helheim-autoloads" t)))
      (let ((autoloads (expand-file-name "autoloads.el" dir))
            (inhibit-message t))
        (loaddefs-generate
         (list (expand-file-name "org-mode/helheim-org-quarto"
                                 helheim-org-quarto-test--modules))
         autoloads nil nil nil t)
        (add-to-list 'load-path dir)
        (load autoloads nil t))
      (load (expand-file-name
             "org-mode/helheim-org-quarto/helheim-org-quarto.el"
             helheim-org-quarto-test--modules)
            nil t)
      (load (expand-file-name "org-mode/helheim-org/helheim-org-keys.el"
                              helheim-org-quarto-test--modules)
            nil t)
      (require 'org)
      (require 'org-archive)
      (require 'org-clock)
      (require 'ox)
      (require 'ob-exp))
  (error (setq helheim-org-quarto-test--load-error err)))

(defun helheim-org-quarto-test--ready ()
  "Fail the current test when the module did not load."
  (when helheim-org-quarto-test--load-error
    (ert-fail (list "loading helheim-org-quarto failed"
                    helheim-org-quarto-test--load-error)))
  ;; Helpers that have no autoload cookie.
  (require 'helheim-org-quarto-lib))

(defun helheim-org-quarto-test--ox-quarto ()
  "Skip the current test without ox-quarto."
  (helheim-org-quarto-test--ready)
  (unless (locate-library "ox-quarto")
    (ert-skip "ox-quarto is not installed"))
  (require 'ox-quarto))

(defun helheim-org-quarto-test--export (text)
  "Return TEXT, Org, exported to Quarto Markdown."
  (let ((org-confirm-babel-evaluate nil)
        (org-mode-hook nil))
    (org-export-string-as text 'quarto nil '(:with-toc nil))))

;;; Loading

(ert-deftest helheim-org-quarto-loads ()
  (helheim-org-quarto-test--ready)
  (should (featurep 'helheim-org-quarto))
  (custom-load-symbol 'helheim-org-quarto)
  (should (assq 'helheim-org-quarto (get 'helheim 'custom-group))))

(ert-deftest helheim-org-quarto-options-accept-their-defaults ()
  (helheim-org-quarto-test--ready)
  (require 'wid-edit)
  (dolist (option '(helheim-org-quarto-frontmatter-defaults
                    helheim-org-quarto-expand-noweb
                    helheim-org-quarto-org-evaluates
                    helheim-org-quarto-languages
                    helheim-org-quarto-strip-jupyter-prefix
                    helheim-org-quarto-export-on-save))
    (let ((widget (widget-convert (get option 'custom-type))))
      (should (widget-apply widget :match (default-value option))))))

;;; Cell languages

(ert-deftest helheim-org-quarto-cell-language ()
  (helheim-org-quarto-test--ready)
  (should (equal (+org-quarto-cell-language "jupyter-python") "python"))
  (should (equal (+org-quarto-cell-language "sh") "bash"))
  (should (equal (+org-quarto-cell-language "r") "r")))

(ert-deftest helheim-org-quarto-src-block-filter ()
  "Only Quarto cells are renamed."
  (helheim-org-quarto-test--ox-quarto)
  (should (equal (+org-quarto-src-block-filter
                  "```{jupyter-python}\nx = 1\n```" 'quarto nil)
                 "```{python}\nx = 1\n```"))
  (should (equal (+org-quarto-src-block-filter
                  "```{jupyter-python}\nx\n```" 'md nil)
                 "```{jupyter-python}\nx\n```")))

;;; Front matter

(ert-deftest helheim-org-quarto-frontmatter-added ()
  (helheim-org-quarto-test--ready)
  (should (equal (+org-quarto-add-frontmatter "---\ntitle: A\n---\n\nBody\n")
                 "---\ntitle: A\nexecute:\n  cache: true\n---\n\nBody\n")))

(ert-deftest helheim-org-quarto-frontmatter-keeps-document-keys ()
  "A document that sets `execute' keeps its own."
  (helheim-org-quarto-test--ready)
  (let ((text "---\nexecute:\n  cache: false\n---\n"))
    (should (equal (+org-quarto-add-frontmatter text) text)))
  (let ((helheim-org-quarto-frontmatter-defaults nil)
        (text "---\ntitle: A\n---\n"))
    (should (equal (+org-quarto-add-frontmatter text) text)))
  ;; No front matter at all: nothing to add to.
  (should (equal (+org-quarto-add-frontmatter "Body\n") "Body\n")))

;;; Export

(ert-deftest helheim-org-quarto-export-expands-noweb ()
  "With :noweb no-export, the Quarto cell still holds the code."
  (helheim-org-quarto-test--ox-quarto)
  (let ((qmd (helheim-org-quarto-test--export
              "#+name: imports\n#+begin_src python\nimport os\n#+end_src\n\n#+begin_src python :noweb no-export\n<<imports>>\nprint(os.sep)\n#+end_src\n")))
    (should-not (string-search "<<imports>>" qmd))
    (should (string-match-p "```{python}\nimport os\nprint(os.sep)" qmd))
    (should (string-search "cache: true" qmd)))
  (let* ((helheim-org-quarto-expand-noweb nil)
         (qmd (helheim-org-quarto-test--export
               "#+name: imports\n#+begin_src python\nimport os\n#+end_src\n\n#+begin_src python :noweb no-export\n<<imports>>\n#+end_src\n")))
    (should (string-search "<<imports>>" qmd))))

(ert-deftest helheim-org-quarto-export-runs-no-code ()
  "Org evaluates nothing when it exports to Quarto."
  (helheim-org-quarto-test--ox-quarto)
  (setq helheim-org-quarto-test--ran nil)
  (helheim-org-quarto-test--export
   "#+begin_src emacs-lisp :exports results\n(setq helheim-org-quarto-test--ran t)\n#+end_src\n")
  (should-not helheim-org-quarto-test--ran)
  ;; Other back-ends still evaluate, as Org does.
  (let ((org-confirm-babel-evaluate nil) (org-mode-hook nil))
    (org-export-string-as
     "#+begin_src emacs-lisp :exports results\n(setq helheim-org-quarto-test--ran t)\n#+end_src\n"
     'ascii t))
  (should helheim-org-quarto-test--ran))

;;; Export on save

(ert-deftest helheim-org-quarto-previewing-needs-a-live-process ()
  (helheim-org-quarto-test--ready)
  (should-not (+org-quarto-previewing-p "/tmp/x.qmd"))
  (with-current-buffer (get-buffer-create "*quarto-preview*")
    (setq-local compilation-arguments
                (list "quarto preview /tmp/x.qmd --no-browser"))
    (unwind-protect
        ;; The buffer alone, with no process, is not a preview.
        (should-not (+org-quarto-previewing-p "/tmp/x.qmd"))
      (kill-buffer))))

(ert-deftest helheim-org-quarto-no-export-on-save-without-preview ()
  (helheim-org-quarto-test--ready)
  (let ((exported nil))
    (cl-letf (((symbol-function 'org-quarto-export-to-qmd)
               (lambda (&rest _) (setq exported t))))
      (with-temp-buffer
        (let ((org-mode-hook nil)) (org-mode))
        (+org-quarto-export-on-save-h)))
    (should-not exported)))

;;; Program

(ert-deftest helheim-org-quarto-missing-program ()
  "A missing quarto gives a message that says what to do."
  (helheim-org-quarto-test--ready)
  (let ((exec-path nil))
    (let ((err (should-error (helheim-org-quarto-check-program)
                             :type 'user-error)))
      (should (string-search "install it" (cadr err))))))

;;; Keys

(ert-deftest helheim-org-quarto-keys ()
  (helheim-org-quarto-test--ready)
  (require 'org-keys)
  (let ((normal (hel-get-nested-hel-keymap org-mode-map 'normal)))
    (should (eq (keymap-lookup normal ", q p") 'helheim-org-quarto-preview))
    (should (eq (keymap-lookup normal ", q ?") 'helheim-org-quarto-menu))
    (should (eq (keymap-lookup normal ", e") 'org-export-dispatch)))
  (dolist (command '(helheim-org-quarto-preview helheim-org-quarto-render
                     helheim-org-quarto-export helheim-org-quarto-menu
                     helheim-org-quarto-stop-preview))
    (should (commandp command))))

;;; helheim-org-quarto-test.el ends here
