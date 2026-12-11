;;; helheim-org-babel-lib.el -*- lexical-binding: t -*-
;;; Commentary:
;;
;; Options and helpers for `helheim-org-babel'.
;; M-x customize-group RET helheim-org-babel lists the options.
;;
;;; Code:

(require 'cl-lib)
(require 'transient)

;;; Options

;;;###autoload
(defgroup helheim-org-babel nil
  "Org Babel: noweb, tangling, sessions, caching and async evaluation."
  :group 'helheim
  :prefix "helheim-org-babel-")

;;;###autoload
(defcustom helheim-org-babel-noweb "no-export"
  "Default `:noweb' header argument of every source block.
\"no-export\"  Expand <<name>> references when a block is executed or
              tangled; exported documents show the reference.
\"yes\"        Expand them everywhere, exports included.
\"no\"         Never expand them (Org's own default).
Other values of the Org manual's \"noweb\" node work too.  A block's
own `:noweb', or a #+PROPERTY: header-args line, wins over this.
Read each time a block is used."
  :type '(choice (const "no-export") (const "yes") (const "no")
                 (const "strip-export") (const "tangle") (const "eval")
                 (string :tag "Other value"))
  :group 'helheim-org-babel)

;;;###autoload
(defcustom helheim-org-babel-cache t
  "Whether source blocks default to `:cache yes'.
A cached block runs again only when its code or header arguments
change; otherwise the result already in the buffer is kept.  Blocks of
`helheim-org-babel-session-languages' are never cached by default: a
skipped block would leave its imports and variables out of a
restarted session.  A block's own `:cache' wins.  Read each time a
block is executed."
  :type 'boolean
  :group 'helheim-org-babel)

;;;###autoload
(defcustom helheim-org-babel-session-languages
  '("python" "R" "shell" "sh" "bash" "zsh")
  "Languages whose blocks run in one session per Org file, asynchronously.
Their blocks default to `:session' named after the language and the
file, `:async yes' (Org's own asynchronous evaluation, which needs a
session) and `:cache no'.  Jupyter blocks (`jupyter-LANG') get
`:async yes' and `:cache no' as well; their session is set by
`helheim-jupyter'.  Give a block `:session none' to run it on its own.
Set it before the language's ob- library is loaded."
  :type '(repeat string)
  :group 'helheim-org-babel)

;;;###autoload
(defcustom helheim-org-babel-async 'all
  "Which blocks without a session run in a background Emacs (ob-async).
`all'       Every block, unless it has `:async no' or its language is
            in `helheim-org-babel-async-excluded-languages'.
`explicit'  Only blocks with `:async yes'.
nil         None.
The result replaces a placeholder when the block finishes; Emacs stays
usable meanwhile.  Blocks in a session use the session's own async
evaluation instead.  Nested evaluation (a :var reference, a noweb
call) and export always run in this Emacs.  Read at each execution."
  :type '(choice (const :tag "Every block that can" all)
                 (const :tag "Only blocks with :async yes" explicit)
                 (const :tag "Never" nil))
  :group 'helheim-org-babel)

;;;###autoload
(defcustom helheim-org-babel-async-excluded-languages
  '("emacs-lisp" "elisp" "org" "calc")
  "Languages that ob-async never runs in a background Emacs.
Emacs Lisp blocks usually change this Emacs, so they stay here."
  :type '(repeat string)
  :group 'helheim-org-babel)

;;;###autoload
(defcustom helheim-org-babel-language-libraries
  '(("sh" . shell) ("bash" . shell) ("zsh" . shell) ("fish" . shell)
    ("elisp" . emacs-lisp) ("C++" . C) ("cpp" . C) ("D" . C)
    ("ipython" . python))
  "Org Babel library suffix of block languages whose name differs.
A block of language LANG loads ob-LANG, unless LANG is listed here:
then it loads the library of the symbol given.  Jupyter blocks are
left to `helheim-jupyter'."
  :type '(alist :key-type (string :tag "Block language")
                :value-type (symbol :tag "ob- library suffix"))
  :group 'helheim-org-babel)

;;;###autoload
(defcustom helheim-org-babel-tangle-on-save t
  "Whether saving an Org file tangles its source blocks.
Only files with a `:tangle' target other than \"no\" are tangled.
Tangling runs no code, except noweb calls written <<name(args)>>.
Can also be set per file, as a file-local variable.  Read at each
save."
  :type 'boolean
  :safe #'booleanp
  :group 'helheim-org-babel)

;;;###autoload
(defcustom helheim-org-babel-tangle-comments "link"
  "Default `:comments' header argument for tangling.
\"link\" writes a comment with a link to the Org block around each
tangled block: \\[helheim-org-babel-jump-to-org] and
\\[helheim-org-babel-detangle] need it.  Use \"no\" for formats that
have no comments, such as JSON, or give those blocks `:comments no'."
  :type '(choice (const "link") (const "no") (const "both")
                 (const "org") (const "noweb"))
  :group 'helheim-org-babel)

;;; Declarations

(defvar org-babel-default-header-args)
(defvar org-babel-load-languages)
(defvar org-babel-pre-tangle-hook)
(defvar org-babel-exp-reference-buffer)
(defvar org-babel-current-src-block-location)
(defvar ob-async-no-async-languages-alist)
(defvar ob-async-inject-variables)
(defvar async-inject-variables-exclude-regexps)
(declare-function org-babel-get-src-block-info "ob-core")
(declare-function org-babel-tangle "ob-tangle")
(declare-function org-babel-tangle-jump-to-org "ob-tangle")
(declare-function org-babel-detangle "ob-tangle")

;;; Header argument defaults

(defconst +org-babel-org-defaults
  '((:noweb . "no") (:cache . "no"))
  "Org's own defaults that this module replaces when they are unchanged.")

(defun +org-babel-default-header-args ()
  "Return the entries this module adds to `org-babel-default-header-args'.
The values are closures, so the options are read when a block is used.
They test `boundp': ob-async copies the variable into a background
Emacs that has none of these options."
  `((:noweb . ,(lambda ()
                 (or (bound-and-true-p helheim-org-babel-noweb) "no")))
    (:cache . ,(lambda ()
                 (if (bound-and-true-p helheim-org-babel-cache) "yes" "no")))
    (:comments . ,(lambda ()
                    (or (bound-and-true-p helheim-org-babel-tangle-comments)
                        "no")))
    (:mkdirp . "yes")))

;;;###autoload
(defun +org-babel-set-default-header-args ()
  "Put this module's defaults into `org-babel-default-header-args'.
A key is replaced only when it still has Org's default value, or is
missing: a value set in the init file is kept."
  (dolist (pair (+org-babel-default-header-args))
    (let ((current (assq (car pair) org-babel-default-header-args)))
      (when (or (null current)
                (equal current (assq (car pair) +org-babel-org-defaults)))
        (setq org-babel-default-header-args
              (cons pair (assq-delete-all (car pair)
                                          (copy-alist
                                           org-babel-default-header-args))))))))

(defun +org-babel-session-defaults (lang)
  "Return the default header arguments of session language LANG."
  ;; The closure calls no function of this file: ob-async copies it into
  ;; a background Emacs that lacks them.  One session per language and file.
  `((:session . ,(lambda ()
                   (format "%s:%s" lang
                           (if buffer-file-name
                               (file-name-nondirectory buffer-file-name)
                             (buffer-name)))))
    (:async . "yes")
    (:cache . "no")))

;;;###autoload
(defun +org-babel-set-session-defaults (lang)
  "Add the session defaults to `org-babel-default-header-args:LANG'.
Keys that the variable already has are kept."
  (let ((var (intern (concat "org-babel-default-header-args:" lang))))
    (unless (boundp var) (set-default var nil))
    (dolist (pair (+org-babel-session-defaults lang))
      (unless (assq (car pair) (default-value var))
        (set-default var (append (default-value var) (list pair)))))))

;;;###autoload
(defun +org-babel-jupyter-defaults-a (_kernel lang)
  "Make `jupyter-LANG' blocks asynchronous and uncached by default.
emacs-jupyter gives them `:async no'; a value set by the user is kept.
After `org-babel-jupyter-make-language-alias'."
  (let ((var (intern (concat "org-babel-default-header-args:jupyter-" lang))))
    (when (boundp var)
      (when (equal (alist-get :async (default-value var)) "no")
        (setf (alist-get :async (default-value var)) "yes"))
      (unless (assq :cache (default-value var))
        (set-default var (append (default-value var)
                                 (list (cons :cache "no"))))))))

;;; Languages on demand

(defvar +org-babel-missing-languages nil
  "Languages with no ob- library, reported once.")

(defun +org-babel-library (lang)
  "Return the ob- library suffix (a symbol) of block language LANG."
  (or (cdr (assoc lang helheim-org-babel-language-libraries))
      (intern lang)))

;;;###autoload
(defun helheim-org-babel-load-language (lang)
  "Load the Org Babel library of block language LANG, if not loaded yet.
Return non-nil when it is loaded.  The language is also added to
`org-babel-load-languages', which the background Emacs of ob-async
loads.  Jupyter blocks are left to `helheim-jupyter'."
  (when (and (stringp lang) (not (string-prefix-p "jupyter" lang)))
    (let* ((suffix (+org-babel-library lang))
           (feature (intern (format "ob-%s" suffix))))
      (cond
       ((featurep feature) t)
       ((member lang +org-babel-missing-languages) nil)
       ((locate-library (symbol-name feature))
        (condition-case err
            (progn
              (require feature)
              (unless (assq suffix org-babel-load-languages)
                ;; At the front: `jupyter' must stay last (helheim-jupyter).
                (push (cons suffix t) org-babel-load-languages))
              t)
          (error
           (push lang +org-babel-missing-languages)
           (display-warning
            'helheim-org-babel
            (format "Loading %s for %s blocks failed: %s"
                    feature lang (error-message-string err)))
           nil)))
       (t
        (push lang +org-babel-missing-languages)
        nil)))))

;;;###autoload
(defun +org-babel-load-language-a (info)
  "Load the Babel library of the block INFO describes; return INFO.
:filter-return advice on `org-babel-get-src-block-info'."
  (when info
    (helheim-org-babel-load-language (car info)))
  info)

(defun +org-babel-buffer-languages ()
  "Return the languages of the source blocks in this buffer."
  (let (languages)
    (save-excursion
      (save-match-data
        (goto-char (point-min))
        (let ((case-fold-search t))
          (while (re-search-forward
                  "^[ \t]*#\\+begin_src[ \t]+\\([^ \t\n]+\\)" nil t)
            (cl-pushnew (match-string-no-properties 1) languages
                        :test #'equal)))))
    languages))

;;;###autoload
(defun +org-babel-load-buffer-languages-h ()
  "Load the Babel libraries of every language in this buffer.
On `org-babel-pre-tangle-hook': a library also tells tangling the file
extension of its language."
  (mapc #'helheim-org-babel-load-language (+org-babel-buffer-languages)))

;;; Async evaluation (ob-async)

(defun +org-babel-session-p (params)
  "Return non-nil when PARAMS name a session."
  (let ((session (cdr (assq :session params))))
    (and session (not (equal session "none")))))

(defun +org-babel-use-ob-async-p (info)
  "Return non-nil when the block INFO describes should go to ob-async.
See `helheim-org-babel-async'."
  (let* ((lang (nth 0 info))
         (params (nth 2 info))
         (async (cdr (assq :async params))))
    (and helheim-org-babel-async
         (featurep 'ob-async)
         ;; Nested evaluation and export need the result now.
         (not org-babel-current-src-block-location)
         (not (bound-and-true-p org-babel-exp-reference-buffer))
         (not (+org-babel-session-p params))
         (not (string-prefix-p "jupyter" lang))
         (not (member lang helheim-org-babel-async-excluded-languages))
         (not (equal async "no"))
         (or async (eq helheim-org-babel-async 'all)))))

(defun +org-babel-readable-p (value)
  "Return non-nil when VALUE prints as text that reads back."
  (condition-case nil
      (progn (read (let ((print-length nil) (print-level nil))
                     (prin1-to-string value)))
             t)
    (error nil)))

(defun +org-babel-unreadable-variables ()
  "Return regexps of the variables ob-async must not copy.
ob-async copies every variable matching `ob-async-inject-variables'
into the background Emacs as text.  A value such as a buffer has none,
and the background Emacs then fails.  Internal variables (with \"--\" in
the name) are left out too: Org's noweb cache gets a buffer only while
ob-async prepares the block, after this list is made."
  (let ((regexps (list "--")))
    (mapatoms
     (lambda (symbol)
       (when (and (boundp symbol)
                  (string-match-p ob-async-inject-variables
                                  (symbol-name symbol))
                  (not (+org-babel-readable-p (symbol-value symbol))))
         (push (concat "\\`" (regexp-quote (symbol-name symbol)) "\\'")
               regexps))))
    regexps))

;;;###autoload
(defun +org-babel-ob-async-a (fn &optional arg info params &rest args)
  "Send a block to ob-async or run it here, as `helheim-org-babel-async' says.
ob-async takes any block with an `:async' argument, `:async no' and
session blocks included.  :around advice on `org-babel-execute-src-block',
outside ob-async's own."
  (let ((block-info (or info (org-babel-get-src-block-info))))
    (if (and block-info (+org-babel-use-ob-async-p block-info))
        (let ((block-info (copy-tree block-info)))
          (unless (assq :async (nth 2 block-info))
            (setf (nth 2 block-info)
                  (append (nth 2 block-info) (list (cons :async "yes")))))
          ;; `dlet': the variables belong to libraries that may load
          ;; after this file, so a plain `let' could bind them lexically.
          (dlet ((async-inject-variables-exclude-regexps
                 (append (+org-babel-unreadable-variables)
                         (bound-and-true-p
                          async-inject-variables-exclude-regexps))))
            (apply fn arg block-info params args)))
      ;; Bypass ob-async for this block.
      (dlet ((ob-async-no-async-languages-alist
             (if block-info
                 (cons (nth 0 block-info)
                       (bound-and-true-p ob-async-no-async-languages-alist))
               (bound-and-true-p ob-async-no-async-languages-alist))))
        (apply fn arg info params args)))))

;;; Tangling

(defun +org-babel-tangle-target-p ()
  "Return non-nil when this buffer has a `:tangle' target other than no."
  (save-excursion
    (save-match-data
      (goto-char (point-min))
      (let ((case-fold-search t) found)
        (while (and (not found)
                    (re-search-forward ":tangle[ \t]+\\([^ \t\n]+\\)" nil t))
          (unless (equal (match-string-no-properties 1) "no")
            (setq found t)))
        found))))

(defun +org-babel-tangle-on-save-h ()
  "Tangle this Org file after it is saved, when it has a tangle target.
See `helheim-org-babel-tangle-on-save'.  On `after-save-hook'."
  (when (and helheim-org-babel-tangle-on-save
             (derived-mode-p 'org-mode)
             (+org-babel-tangle-target-p))
    (condition-case err
        ;; `save-buffer' is on `org-babel-pre-tangle-hook': it would save
        ;; again from inside this hook.
        (let ((org-babel-pre-tangle-hook
               (remq 'save-buffer org-babel-pre-tangle-hook)))
          (org-babel-tangle))
      (error
       (message "helheim-org-babel: tangling %s on save failed: %s"
                (buffer-name) (error-message-string err))))))

;;;###autoload
(defun +org-babel-tangle-on-save-setup-h ()
  "Tangle this Org buffer on save.  On `org-mode-hook'."
  (add-hook 'after-save-hook #'+org-babel-tangle-on-save-h nil t))

;;; Commands

;;;###autoload
(defun helheim-org-babel-tangle-block ()
  "Tangle only the source block at point."
  (interactive)
  (org-babel-tangle '(4)))

;;;###autoload
(defun helheim-org-babel-jump-to-org ()
  "Go from tangled code at point to its block in the Org file.
Needs the link comments of `:comments link' around the code."
  (interactive)
  (require 'ob-tangle)
  (condition-case nil
      (org-babel-tangle-jump-to-org)
    (error
     (user-error "No Org block around point: tangle with `:comments link' \
(`helheim-org-babel-tangle-comments') to jump back"))))

;;;###autoload
(defun helheim-org-babel-detangle (&optional file)
  "Copy changes made in a tangled FILE back into its Org blocks.
In a tangled file, FILE is that file; in an Org buffer, ask for it.
Needs the link comments of `:comments link'."
  (interactive
   (list (if (derived-mode-p 'org-mode)
             (read-file-name "Detangle file: " nil nil t)
           buffer-file-name)))
  (require 'ob-tangle)
  (unless file
    (user-error "This buffer visits no file to detangle"))
  (let ((count (save-window-excursion (org-babel-detangle file))))
    (when (eq count 0)
      (message "No tangled blocks in %s: tangle with `:comments link' first"
               (file-name-nondirectory file)))
    count))

;;;###autoload (autoload 'helheim-org-babel-menu "helheim-org-babel-lib" nil t)
(transient-define-prefix helheim-org-babel-menu ()
  "Menu of Org Babel commands: execute, tangle, navigate and sessions."
  [["Execute"
    ("e" "block" org-babel-execute-src-block)
    ("s" "subtree" org-babel-execute-subtree)
    ("E" "buffer" org-babel-execute-buffer)
    ("k" "remove result" org-babel-remove-result-one-or-many)]
   ["Tangle"
    ("t" "file" org-babel-tangle)
    ("T" "block at point" helheim-org-babel-tangle-block)
    ("d" "detangle" helheim-org-babel-detangle)]
   ["Look"
    ("v" "expanded block (noweb)" org-babel-expand-src-block)
    ("i" "block info" org-babel-view-src-block-info)
    ("j" "jump to named block" org-babel-goto-named-src-block)
    ("n" "next block" org-babel-next-src-block :transient t)
    ("p" "previous block" org-babel-previous-src-block :transient t)]
   ["Session"
    ("z" "switch to session" org-babel-switch-to-session)]])

;;; .
(provide 'helheim-org-babel-lib)
;;; helheim-org-babel-lib.el ends here
