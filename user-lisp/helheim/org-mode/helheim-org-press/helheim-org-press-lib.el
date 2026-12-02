;;; helheim-org-press-lib.el                         -*- lexical-binding: t -*-
;;; Commentary:
;;
;; Library for `helheim-org-press': discover per-project `ox-publish'
;; specifications and run the native `org-publish' commands on them.
;;
;; A project (in the `project.el' sense) opts in by placing a file named
;; `helheim-org-press-config-file' ("publish.el" by default) in its root.
;; The file holds one quoted list with the same shape as
;; `org-publish-project-alist':
;;
;;   (("notes"
;;     :base-directory "notes"
;;     :publishing-directory "public"
;;     :publishing-function org-html-publish-to-html
;;     :recursive t)
;;    ("static" ...)
;;    ("site" :components ("notes" "static")))
;;
;; The file is READ AS DATA with `read' and never evaluated, so opening or
;; publishing a cloned repository cannot run code from it. Function-valued
;; properties may only name functions by symbol; `lambda' forms are refused.
;;
;; Relative `:base-directory' and `:publishing-directory' values are resolved
;; against the project root. Project names are suffixed with "@<root dir
;; name>" so that two repositories which both define "site" keep separate
;; `org-publish' timestamp caches.
;;
;; The specs are never added to the global `org-publish-project-alist'. They
;; are prepended to it with a `let' binding for the duration of each command,
;; so native `org-publish' commands keep working unchanged.
;;
;;; Code:

(require 'cl-lib)
(require 'project)
(require 'ox-publish)

(defcustom helheim-org-press-config-file "publish.el"
  "Name of the file in a project root that holds its publishing specs.
The file contains one quoted list shaped like `org-publish-project-alist'.
It is read as data and never evaluated."
  :type 'string
  :group 'helheim)

(defconst helheim-org-press--directory-properties
  '(:base-directory :publishing-directory)
  "Spec properties whose relative values resolve against the project root.")

;;; Discovery

(defun helheim-org-press-root (&optional dir)
  "Return the root of the `project.el' project at DIR if it has a config file.
DIR defaults to `default-directory'. Return nil otherwise."
  (when-let* ((project (project-current nil (or dir default-directory)))
              (root (file-name-as-directory
                     (expand-file-name (project-root project)))))
    (when (file-exists-p (expand-file-name helheim-org-press-config-file root))
      root)))

(defun helheim-org-press--root-or-error ()
  "Return the current publishing root or signal a `user-error'."
  (or (helheim-org-press-root)
      (user-error "No %s in the current project root (create one with `%s')"
                  helheim-org-press-config-file
                  'helheim-org-press-find-config)))

;;; Reading and validating

(defun helheim-org-press--check-no-code (form file)
  "Signal a `user-error' if FORM contains executable code.
FILE is used in the error message only."
  (cond ((and (consp form) (memq (car form) '(lambda closure function)))
         (user-error "%s: `%s' forms are not allowed; name functions by symbol"
                     file (car form)))
        ((consp form)
         ;; Walk dotted pairs as well as proper lists.
         (helheim-org-press--check-no-code (car form) file)
         (helheim-org-press--check-no-code (cdr form) file))
        ((and (functionp form) (not (symbolp form)))
         (user-error "%s: compiled functions are not allowed" file))
        ((or (vectorp form) (recordp form))
         (user-error "%s: vectors and records are not allowed" file))))

(defun helheim-org-press--validate (specs file)
  "Signal a `user-error' unless SPECS is a well-formed list of project specs.
FILE is used in error messages only."
  (unless (and (listp specs) specs)
    (user-error "%s: expected a non-empty list of (NAME . PROPERTIES)" file))
  (dolist (spec specs)
    (unless (and (consp spec) (stringp (car spec)) (proper-list-p (cdr spec)))
      (user-error "%s: malformed spec %S" file spec))
    (let ((plist (cdr spec)))
      (unless (cl-evenp (length plist))
        (user-error "%s: odd number of properties in %S" file (car spec)))
      (cl-loop for key in plist by #'cddr
               unless (keywordp key)
               do (user-error "%s: property %S of %S is not a keyword"
                              file key (car spec)))))
  (helheim-org-press--check-no-code specs file))

(defun helheim-org-press-qualify-name (name root)
  "Return NAME qualified by the directory name of ROOT."
  (format "%s@%s" name (file-name-nondirectory (directory-file-name root))))

(defun helheim-org-press--resolve (spec root names)
  "Return SPEC with names qualified and directories resolved against ROOT.
NAMES is the list of unqualified project names defined in the same file;
`:components' entries found in it are qualified as well."
  (let ((plist (copy-sequence (cdr spec))))
    (dolist (prop helheim-org-press--directory-properties)
      (when-let* ((dir (plist-get plist prop))
                  ((stringp dir)))
        (setq plist (plist-put plist prop
                               (file-name-as-directory
                                (expand-file-name dir root))))))
    (when-let* ((components (plist-get plist :components)))
      (setq plist (plist-put plist :components
                             (mapcar (lambda (c)
                                       (if (member c names)
                                           (helheim-org-press-qualify-name c root)
                                         c))
                                     (ensure-list components)))))
    (cons (helheim-org-press-qualify-name (car spec) root) plist)))

(defun helheim-org-press-read-config (root)
  "Read, validate and resolve the publishing config of ROOT.
Return a list shaped like `org-publish-project-alist'. The file is read
with `read' and never evaluated."
  (let* ((file (expand-file-name helheim-org-press-config-file root))
         (specs (with-temp-buffer
                  (insert-file-contents file)
                  (goto-char (point-min))
                  (condition-case err
                      (prog1 (read (current-buffer))
                        ;; Anything but comments and whitespace after the list
                        ;; is probably a mistake, such as a second list.
                        (skip-chars-forward " \t\n")
                        (while (looking-at-p ";")
                          (forward-line 1)
                          (skip-chars-forward " \t\n"))
                        (unless (eobp)
                          (user-error "%s: expected exactly one list" file)))
                    (end-of-file
                     (user-error "%s: empty or unbalanced file" file))
                    (invalid-read-syntax
                     (user-error "%s: invalid syntax: %S" file (cdr err))))))
         ;; Accept an optional leading quote: '((...)) reads as (quote ...).
         (specs (if (eq (car-safe specs) 'quote) (cadr specs) specs)))
    (helheim-org-press--validate specs file)
    (let ((names (mapcar #'car specs)))
      (mapcar (lambda (spec) (helheim-org-press--resolve spec root names))
              specs))))

;;; Running native commands with the project's specs

(defun helheim-org-press-project-alist (&optional root)
  "Return the specs of ROOT followed by `org-publish-project-alist'.
ROOT defaults to the current publishing root."
  (append (helheim-org-press-read-config
           (or root (helheim-org-press--root-or-error)))
          org-publish-project-alist))

(defmacro helheim-org-press-with-project (root &rest body)
  "Evaluate BODY with ROOT's specs prepended to `org-publish-project-alist'."
  (declare (indent 1) (debug t))
  `(let ((org-publish-project-alist (helheim-org-press-project-alist ,root)))
     ,@body))

(defun helheim-org-press--read-project (root prompt)
  "Read one of ROOT's project names with PROMPT; return its spec.
The project owning the current file is the default."
  (let* ((specs (helheim-org-press-read-config root))
         (default (when-let* ((file (buffer-file-name (buffer-base-buffer))))
                    (let ((org-publish-project-alist specs))
                      (car (org-publish-get-project-from-filename file 'up)))))
         (name (completing-read (format-prompt prompt default)
                                (mapcar #'car specs) nil t nil nil default)))
    (assoc name specs)))

;;; Preview

(defun helheim-org-press-html-output-file (file project)
  "Return the HTML file that PROJECT publishes for FILE, or nil.
Return nil when PROJECT does not publish with `org-html-publish-to-html'."
  (let* ((fns (ensure-list (org-publish-property
                            :publishing-function project
                            'org-html-publish-to-html)))
         (base (org-publish-property :base-directory project))
         (pub (org-publish-property :publishing-directory project)))
    (when (and (memq 'org-html-publish-to-html fns) base pub)
      (concat (file-name-sans-extension
               (expand-file-name (file-relative-name file base) pub))
              "."
              (or (org-publish-property :html-extension project)
                  org-html-extension)))))

(defun helheim-org-press--index-file (project)
  "Return the index.html of PROJECT's publishing directory, or nil."
  (when-let* ((pub (org-publish-property :publishing-directory project)))
    (expand-file-name "index.html" pub)))

;;; Config template

(defconst helheim-org-press-config-template
  ";; -*- mode: lisp-data -*-
;; Publishing projects for this directory, read by `helheim-org-press'.
;; Same shape as `org-publish-project-alist'. This file is read as data,
;; never evaluated: name functions by symbol, do not write lambdas.
;; Relative directories resolve against this file's directory.

((\"notes\"
  :base-directory \".\"
  :base-extension \"org\"
  :recursive t
  :exclude \"^public/\"
  :publishing-directory \"public\"
  :publishing-function org-html-publish-to-html
  :with-toc t
  :section-numbers nil
  :auto-sitemap t
  :sitemap-filename \"index.org\"
  :sitemap-title \"Index\")
 (\"assets\"
  :base-directory \".\"
  :base-extension \"css\\\\|js\\\\|png\\\\|jpg\\\\|svg\\\\|pdf\"
  :recursive t
  :exclude \"^public/\"
  :publishing-directory \"public\"
  :publishing-function org-publish-attachment)
 (\"site\" :components (\"notes\" \"assets\")))
"
  "Initial contents for a new `helheim-org-press-config-file'.")

;;; Commands

;;;###autoload
(defun helheim-org-press-publish (project &optional force)
  "Publish PROJECT from the current project's publishing config.
Interactively, prompt for a project, defaulting to the one that owns the
current file. With prefix argument FORCE, republish unchanged files too."
  (interactive
   (let ((root (helheim-org-press--root-or-error)))
     (list (helheim-org-press--read-project root "Publish project")
           current-prefix-arg)))
  (helheim-org-press-with-project nil
    (org-publish project force)))

;;;###autoload
(defun helheim-org-press-publish-all (&optional force)
  "Publish every project in the current project's publishing config.
With prefix argument FORCE, republish unchanged files too."
  (interactive "P")
  (let ((root (helheim-org-press--root-or-error)))
    (helheim-org-press-with-project root
      (dolist (project (helheim-org-press-read-config root))
        (org-publish project force)))))

;;;###autoload
(defun helheim-org-press-publish-current-file (&optional force)
  "Publish the current file with the current project's publishing config.
With prefix argument FORCE, publish it even if it has not changed."
  (interactive "P")
  (helheim-org-press-with-project nil
    (org-publish-current-file force)))

;;;###autoload
(defun helheim-org-press-preview (&optional force)
  "Publish the current file and open its HTML output in a browser.
When the current file is not part of a publishing project, prompt for a
project and open the index.html of its publishing directory. With prefix
argument FORCE, republish even if nothing changed."
  (interactive "P")
  (let* ((root (helheim-org-press--root-or-error))
         (file (buffer-file-name (buffer-base-buffer)))
         (target
          (helheim-org-press-with-project root
            (if-let* ((file)
                      (project (org-publish-get-project-from-filename file)))
                (prog1 (or (helheim-org-press-html-output-file file project)
                           (user-error "Project %S does not publish to HTML"
                                       (car project)))
                  (org-publish-current-file force))
              (let ((project (helheim-org-press--read-project
                              root "Preview project")))
                (org-publish project force)
                (helheim-org-press--index-file project))))))
    (unless (and target (file-exists-p target))
      (user-error "Nothing to preview: %s does not exist"
                  (or target "the index file")))
    (browse-url-of-file target)))

;;;###autoload
(defun helheim-org-press-find-config ()
  "Visit the publishing config of the current `project.el' project.
Insert `helheim-org-press-config-template' when the file is new."
  (interactive)
  (let* ((project (or (project-current)
                      (user-error "Not in a project")))
         (file (expand-file-name helheim-org-press-config-file
                                 (project-root project)))
         (new (not (file-exists-p file))))
    (find-file file)
    (when (and new (zerop (buffer-size)))
      (insert helheim-org-press-config-template)
      (goto-char (point-min)))))

(provide 'helheim-org-press '(lib))
;;; helheim-org-press-lib.el ends here
