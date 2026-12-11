;;; helheim-setup.el -*- lexical-binding: t -*-
;;; Commentary:
;;
;; `helheim-setup' does not rearrange blocks of code — it is not declarative,
;; just syntactic sugar.
;;
;; It allows create local macros that are exist only withing the scope
;; of `helheim-setup'. A form in the body whose car is a keyword from
;; `helheim-setup-macros' and expanded in place by `macroexpand-all',
;; while all other forms passed through untouched.
;;
;; Use `helheim-setup-define' to define new keywords.
;;
;; User options (all in the `helheim-setup' customize group):
;;
;;   `helheim-disabled-packages'   skip every (setup NAME ...) block for NAME
;;   `helheim-package-recipes'     override the recipe `:install' uses
;;   `helheim-setup-demote-errors' report errors in deferred bodies as warnings
;;   `helheim-initial-deferred-task-timeout', `helheim-deferred-task-timeout'
;;                                 pacing of `:defer' bodies
;;
;;; Code:

(eval-when-compile (require 'cl-macs))
(require 'subr-x)
(require 'dash)
(require 'helheim-lib)

(defvar helheim-package-manager) ; defined in helheim-core.el

;;; User options

(defgroup helheim-setup nil
  "The `helheim-setup' macro: package installation and deferred configuration."
  :group 'helheim
  :prefix "helheim-")

(defcustom helheim-disabled-packages nil
  "Names of `helheim-setup' blocks that must be skipped.
A (setup NAME ...) form whose NAME is in this list does nothing at all:
the package is not installed and none of the body runs. This is the
supported way to switch off one package of a Helheim module without
forking the module.

The list is consulted when the form is evaluated, so set it in init.el
BEFORE the module (or `helheim-core') is loaded:

    (setopt helheim-disabled-packages \\='(which-key-posframe treemacs))
    (require \\='helheim-core)

Every block with that NAME is skipped. Keys that other blocks bind to
commands of a disabled package are left alone: rebind them yourself."
  :type '(repeat (symbol :tag "Setup name"))
  :group 'helheim-setup)

(defcustom helheim-package-recipes nil
  "Alist of (PACKAGE . RECIPE) overriding the recipes `:install' uses.
PACKAGE is a symbol. RECIPE is a property list in Elpaca's recipe
dialect; its keys are merged over the recipe the module declares, so
only the keys you name change:

    (setopt helheim-package-recipes
            \\='((hel-collection :host github :repo \"me/hel-collection\"
                              :branch \"testing\")))

The alist is consulted when a package is queued for installation, so
set it in init.el before `helheim-core' is loaded. Under Elpaca it also
applies to packages installed as dependencies (`helheim-core' puts
`helheim-elpaca-recipe-override' on `elpaca-recipe-functions'); under
straight.el only to packages that a `helheim-setup' form installs with
`:install'.

Changing a recipe does not touch a package that is already installed:
delete its source and build directories, then restart Emacs."
  :type '(alist :key-type (symbol :tag "Package")
                :value-type (plist :tag "Recipe"))
  :group 'helheim-setup)

(defcustom helheim-setup-demote-errors t
  "Whether an error in a deferred `helheim-setup' body becomes a warning.
Deferred bodies are the ones that do not run while init.el is being
read: the body of a block that has `:install' (under Elpaca) or `:after',
and the bodies of `:after-load', `:after-init' and `:defer'.

When non-nil, such an error is shown in the *Warnings* buffer with the
name of the setup block, and the rest of the configuration carries on.
When nil, the error is signaled as usual. Errors are never demoted while
`debug-on-error' is non-nil, so the debugger still shows a backtrace."
  :type 'boolean
  :group 'helheim-setup)

;;; Utils

(defsubst helheim-setup-unprogn (body)
  "`macroexp-unprogn' BODY and delete all nil items from it."
  (->> (macroexp-unprogn body)
       (delete (list nil))
       (delq nil)))

(defsubst helheim-setup--unquote (form)
  "Strip a leading `\\='' (`quote') or `#\\='' (`function') from FORM."
  (if (memq (car-safe form) '(quote function))
      (cadr form)
    form))

(defun helheim-setup--split-keyword-args (args &optional allowed keyword)
  "Split ARGS list into keyword-value pairs and remaining arguments.
Returns a cons cell (PLIST . REST) where:
PLIST is a list with keyword-value pairs from the beginning of ARGS list;
REST contains all other elements.

When ALLOWED is non-nil it is the list of options the calling KEYWORD
accepts; any other leading keyword in ARGS signals an error."
  (let (plist)
    (while (keywordp (car-safe args))
      (when (and allowed (not (memq (car args) allowed)))
        (error "`%s': unknown option %S (expected %s)"
               keyword (car args)
               (mapconcat #'symbol-name allowed ", ")))
      (cl-callf plist-put plist (car args) (cadr args))
      (cl-callf cddr args)) ; advance by 2
    (cons plist args)))

(defun helheim-setup--plist-merge (plist overrides)
  "Return a copy of PLIST with the properties of OVERRIDES put on top."
  (let ((result (copy-sequence plist)))
    (cl-loop for (key value) on overrides by #'cddr
             do (setq result (plist-put result key value)))
    result))

(defun helheim-setup--function-symbol-p (object)
  "Return non-nil if OBJECT is a symbol that can name a function or a hook."
  (and object
       (symbolp object)
       (not (eq object t))
       (not (keywordp object))))

(defun helheim-setup--lambda-form-p (form)
  "Return non-nil if FORM is an expression that evaluates to a function.
That is a `lambda' or `defun' form, optionally behind `#\\=''."
  (or (memq (car-safe form) '(lambda defun))
      (and (eq (car-safe form) 'function)
           (eq (car-safe (cadr form)) 'lambda))))

;;; The expander

(defvar helheim-setup-macros nil
  "Alist of (KEYWORD . EXPANDER) used as a `macroexpand-all' environment.")

(defvar helheim-setup--context nil
  "Alist holding the context of the `helheim-setup' form being expanded.
Keyword macros can extend it with `helheim-setup--expand', and read from
it with `helheim-setup-context'. Bound only during macro expansion.")

(defvar helheim-setup--wrappers nil
  "Alist of (KIND . VALUE) requests to wrap the body of a `helheim-setup' form.
A keyword whose job is to enclose the whole body (like `:when',
`:after', `:elpaca') cannot expand in place, so the process is
two-phase:
  1. The macro pushes a request here and expands to nil.
  2. The counterpart `helheim-setup--wrap-KIND' function, once the body is
     expanded, collects every request of its own KIND here and wraps the
     body accordingly.

A keyword may be used several times in one form: all the requests are
honored (see `helheim-setup--requests').

Bound only during macro expansion.")

(defun helheim-setup--requests (kind)
  "Return the values of all KIND requests in `helheim-setup--wrappers'.
The values are in the order the keywords were written."
  (let (values)
    (pcase-dolist (`(,request-kind . ,value) helheim-setup--wrappers)
      (when (eq request-kind kind)
        (push value values)))
    values))

(defmacro helheim-setup--expand (body context)
  "Expand BODY with CONTEXT prepended to the expansion context.
CONTEXT is an alist of (KEY . VALUE) pairs."
  (declare (indent 1))
  `(let ((helheim-setup--context (append ,context helheim-setup--context)))
     (helheim-setup--expand-1 ,body)))

(defun helheim-setup--expand-1 (body)
  "Expand keyword macros from `helheim-setup-macros' in BODY."
  (helheim-setup--check-keywords body)
  (macroexpand-all (macroexp-progn body)
                   (append helheim-setup-macros
                           macroexpand-all-environment)))

(defun helheim-setup--check-keywords (body)
  "Signal an error if a form in BODY starts with an unknown keyword.
Only the forms of BODY itself are checked, because only there a keyword
is known to be in function position. A typo like (:bnid ...) is caught
here, at expansion, instead of failing later as a void function."
  (dolist (form body)
    (let ((head (car-safe form)))
      (when (and (keywordp head)
                 (not (assq head helheim-setup-macros)))
        (error "unknown keyword `%s'; known keywords: %s"
               head
               (mapconcat #'symbol-name
                          (sort (mapcar #'car helheim-setup-macros)
                                #'string<)
                          " "))))))

(defun helheim-setup-context (key)
  "Return the value of KEY in the context of the `helheim-setup' form.
The keys are `feature' (the NAME of the form), `mode', `hook' and `keymap'."
  (or (alist-get key helheim-setup--context)
      (error "cannot deduce %S from context" key)))

;;; Error reporting

(defun helheim-setup-report-error (name context err)
  "Report the error ERR raised in the setup block NAME.
CONTEXT is a string naming the part of the block that failed, such as
\":after-load\", or nil for the body itself. NAME is nil when the block
is not known.

Display a warning of level `:error', so it is shown even when
`warning-minimum-level' hides ordinary warnings. If
`helheim-setup-demote-errors' is nil, signal ERR again instead."
  (if helheim-setup-demote-errors
      (display-warning 'helheim
                       (format "%s%s failed: %s"
                               (if name (format "(setup %s)" name) "Helheim")
                               (if context (concat " " context) "")
                               (error-message-string err))
                       :error)
    (signal (car err) (cdr err))))

(defmacro helheim-setup--protect (name context &rest body)
  "Evaluate BODY, reporting an error with `helheim-setup-report-error'.
NAME is the (unquoted) name of the setup block, CONTEXT a string or nil.
With `debug-on-error' non-nil the error enters the debugger instead."
  (declare (indent 2) (debug (sexp sexp body)))
  `(condition-case-unless-debug err
       ,(macroexp-progn body)
     (error (helheim-setup-report-error ',name ,context err))))

;;; Defining keywords

(defmacro helheim-setup-define (name args &rest body)
  "Define NAME as a `helheim-setup'-local macro.

This is a `cl-defmacro' for macros that exist only within the scope of
a `helheim-setup' form, and takes the same arguments `cl-defmacro' does.

The `declare' form, besides the standard `indent' and `debug' keys, accepts:

  (repeatable t)  Apply the expander to each successive group of arguments,
                  the group size being the number of arguments in ARGS.
                  ARGS must therefore be fixed-arity: neither `&optional'
                  nor `&rest' can appear in it.

\(fn NAME (ARGS...) [DOCSTRING] [DECL] BODY...)"
  (declare (indent defun)
           (doc-string 3)
           (debug ( &define sexp lambda-list
                    [&optional stringp]
                    [&optional ("declare" &rest sexp)]
                    def-body)))
  (let ((docstring (if (stringp (car body))
                       (pop body)))
        repeatable
        properties)
    (pcase (car body)
      (`(declare . ,declarations)
       (pop body)
       (dolist (declaration declarations)
         (pcase declaration
           (`(indent ,value)
            (push `(put ,name 'lisp-indent-function ',value) properties))
           (`(debug ,value)
            (push `(put ,name 'edebug-form-spec ',value) properties))
           (`(repeatable ,value)
            (setq repeatable value))
           (_
            (error "helheim-setup-define: unknown declaration %S in %S" declaration name))))))
    (let ((expander `(lambda ,args ,@body)))
      (if repeatable
          (-let [(arity . max-arity) (func-arity expander)]
            (when (zerop arity)
              (error "helheim-setup-define: %S is `repeatable' but takes no arguments" name))
            (unless (eql arity max-arity) ;; max-arity can be symbol 'many
              (error "helheim-setup-define: %S is `repeatable' but its arglist is not fixed-arity: %S" name args))
            (setq expander `(helheim-setup--make-repeatable ,expander ,arity ,name)))
        ;; Else allow expander supports full Common Lisp arguments conventions
        (setq expander `(cl-function ,expander)))
      `(progn
         (setf (alist-get ,name helheim-setup-macros) ,expander)
         ;; Record where the keyword was defined, so "gd" (native "M-.")
         ;; on it inside a `helheim-setup' form jumps here.
         (put ,name 'helheim-setup-definition-file
              (or load-file-name buffer-file-name))
         ,@(when docstring
             `((put ,name 'helheim-setup-documentation ,docstring)))
         ,@(nreverse properties)
         ,name))))

(defun helheim-setup--make-repeatable (expander n &optional keyword)
  "Return an expander applying EXPANDER to each successive group of N arguments.
KEYWORD names the keyword in the error for a wrong number of arguments."
  (lambda (&rest args)
    (unless (zerop (mod (length args) n))
      (error "`%s' takes its arguments in groups of %d, got %d"
             (or keyword "keyword") n (length args)))
    (macroexp-progn
     (->> args
          (-partition n)
          (-map (lambda (group)
                  (apply expander group)))))))

(defun helheim-setup--xref-def-function (symbol)
  "Return an elisp xref location for SYMBOL if it is a `helheim-setup' keyword.
Registered on `elisp-xref-find-def-functions' so that \\[xref-find-definitions]
on a keyword inside a `helheim-setup' form jumps to its `helheim-setup-define'."
  (require 'elisp-mode)
  (if-let* (((assq symbol helheim-setup-macros))
            (file (get symbol 'helheim-setup-definition-file)))
       (list (elisp--xref-make-xref nil symbol file))))

(add-to-list 'elisp-xref-find-def-functions
             #'helheim-setup--xref-def-function)

;;; The macro

(defmacro helheim-setup (name &rest body)
  "Configure the feature or package NAME.

A form in BODY whose car is a keyword from `helheim-setup-macros' is
expanded in place, at any depth: BODY is walked by `macroexpand-all', so
a keyword nested inside a `when', a `let' or a `with-eval-after-load'
expands just as one written at the top of BODY does. Data behind `quote'
is left alone. Any other form is passed through untouched.

NAME is a feature symbol. The default context is derived from it: the
mode is NAME, or NAME-mode unless NAME already ends in `-mode', the
keymap is MODE-map and the hook is MODE-hook.

The whole form is skipped, when it is evaluated, if NAME is a member of
`helheim-disabled-packages'.

A mistake that can be detected while the form is expanded (an unknown
keyword, a malformed argument) signals an error that names the form. An
error raised later, inside a deferred body, is reported as a warning that
names the form; see `helheim-setup-demote-errors'.

\(fn NAME &rest BODY)"
  (declare (indent 1)
           (debug (sexp &rest sexp)))
  (unless (symbolp name)
    (error "helheim-setup: NAME must be a symbol, got %S" name))
  (let* ((mode (if (string-suffix-p "-mode" (symbol-name name))
                   name
                 (intern (format "%s-mode" name))))
         (helheim-setup--context
          `((feature . ,name)
            (mode . ,mode)
            (hook . ,(intern (format "%s-hook" mode)))
            (keymap . ,(intern (format "%s-map" mode)))))
         (helheim-setup--wrappers nil)
         ;; Bind the two dynamic variables above *before* the body is
         ;; expanded — `let*' sequencing is doing real work here, the
         ;; expanders run inside their dynamic extent.
         (body (condition-case-unless-debug err
                   (helheim-setup--expand-1 body)
                 (error
                  (error "helheim-setup: in (setup %s): %s"
                         name
                         (string-remove-prefix "helheim-setup: "
                                               (error-message-string err)))))))
    ;; Innermost first: `:after' sits closest to the body, the
    ;; `helheim-disabled-packages' check is outermost.
    (->> body
         (helheim-setup--wrap-protect name)
         (helheim-setup--wrap-after)
         (helheim-setup--wrap-elpaca)
         (helheim-setup--wrap-when)
         (helheim-setup--wrap-disabled name))))

(defun helheim-setup--wrap-disabled (name body)
  "Make BODY a no-op when NAME is in `helheim-disabled-packages'.
The test is made when the form is evaluated, not when it is expanded, so
it also works in byte-compiled files."
  `(unless (memq ',name helheim-disabled-packages)
     ,@(helheim-setup-unprogn body)))

(defun helheim-setup--wrap-protect (name body)
  "Make BODY report its errors under NAME if the form defers it.
Only a body that `:after' or `:elpaca' moves out of the normal flow of
init.el is wrapped: an error there would otherwise be lost or shown
without any hint of where it came from. A body that runs in place is
left alone, so an error in it stops the load as any error does."
  (let ((forms (helheim-setup-unprogn body)))
    (if (and forms
             (or (helheim-setup--requests 'after)
                 (helheim-setup--requests 'elpaca)))
        `(helheim-setup--protect ,name nil ,@forms)
      body)))

(put 'helheim-setup 'function-documentation '(helheim-setup--make-docstring))

(defun helheim-setup--make-docstring ()
  "Return the docstring for `helheim-setup'."
  (with-temp-buffer
    ;; Read the docstring from the function object, not the symbol, because
    ;; the symbol's `function-documentation' is this very function, so
    ;; `(documentation 'helheim-setup)' is a recursion.
    (insert (documentation (symbol-function 'helheim-setup) 'raw)
            "\n\n")
    (when helheim-setup-macros
      (insert "Within BODY, the following context-local keyword macros are defined:")
      (fill-paragraph)
      (dolist (keyword (->> helheim-setup-macros
                            (reverse)
                            (-map #'-first-item)))
        (insert "\n" (make-separator-line) "\n"
                (or (get keyword 'helheim-setup-documentation)
                    "No documentation."))))
    (buffer-string)))

(defalias 'setup 'helheim-setup
  "Compatibility alias for `helheim-setup'.
Helheim used to build on the `setup.el' package and its `setup' macro;
the expander is now our own. The name is kept so existing configurations
keep working.")

;; Indentation and edebug specs live on the symbol and do not follow an alias.
(put 'setup 'lisp-indent-function 1)
(put 'setup 'edebug-form-spec '(sexp &rest sexp))

;;; :install
;;;; :install

(defun helheim-setup--package-manager ()
  "Return the value of `helheim-package-manager', or signal an error.
The value is `elpaca', `straight', or nil when the variable is nil or
unbound: then the installation keywords do nothing and packages are
expected to be on the `load-path' already (the test suites rely on it)."
  (pcase (bound-and-true-p helheim-package-manager)
    ((and (or 'elpaca 'straight 'nil) manager) manager)
    (other
     (error "`helheim-package-manager' must be `elpaca' or `straight', got %S"
            other))))

(defun helheim-setup-package-queued-p (package)
  "Return non-nil if Elpaca already has PACKAGE in its queues.
Elpaca keeps one body per package and warns about a second order for
the same one. Two modules that need the same package and do not load
each other can therefore write

  (helheim-setup PACKAGE
    (:when (not (helheim-setup-package-queued-p \\='PACKAGE)))
    (:install t))

and configure the package in a separate form without `:install'.
Always nil with another package manager, which installs twice safely."
  (and (eq (helheim-setup--package-manager) 'elpaca)
       (fboundp 'elpaca-get)
       (elpaca-get package)
       t))

(helheim-setup-define :install (package &rest recipe)
  "\(:install PACKAGE &rest RECIPE)
\(:install t)
\(:install nil)

Install PACKAGE using package manager specified in `helheim-package-manager'.
RECIPE should be written in Elpaca's recipe dialect.

If PACKAGE is t, install the package named like the current feature.
If PACKAGE is nil, install nothing (the feature is built into Emacs).

The user can replace or extend RECIPE with `helheim-package-recipes'.

Under Elpaca the body of the form runs only after the package has been
installed and activated. `:install' may be used several times in one
form: every package is installed, and the body runs after all of them."
  (unless (zerop (mod (length recipe) 2))
    (error "`:install': recipe is not a property list: %S" recipe))
  (pcase (helheim-setup--package-manager)
    ('nil nil)
    ('elpaca `(:elpaca ,package ,@recipe))
    ('straight
     (if (null package)
         `(:straight nil)
       ;; The recipe is computed when the form is evaluated, so that
       ;; `helheim-package-recipes' is honored in compiled files too.
       `(straight-use-package
         (helheim-setup-straight-recipe
          ',(if (eq package t) (helheim-setup-context 'feature) package)
          ',recipe))))))

(defun helheim-setup-straight-recipe (package recipe)
  "Return the straight.el recipe for PACKAGE declared with the Elpaca RECIPE.
The entry for PACKAGE in `helheim-package-recipes', if any, is merged
over RECIPE first. The result is PACKAGE alone when there is no recipe."
  (let ((recipe (helheim-setup--elpaca-recipe-to-straight
                 (helheim-setup--plist-merge
                  recipe (alist-get package helheim-package-recipes)))))
    (if recipe
        (cons package recipe)
      package)))

(defun helheim-setup--elpaca-recipe-to-straight (recipe)
  "Translate the Elpaca RECIPE plist into its Straight equivalent.
Currently only `:repo' translates to `:local-repo' when PATH is a local
filesystem path. Straight reserves `:repo' for the remote."
  (unless (zerop (mod (length recipe) 2))
    (error "helheim-setup: recipe is not a property list: %S" recipe))
  (->> recipe
       (-partition 2)
       (-mapcat (-lambda ((key value))
                  (if (and (eq key :repo)
                           (helheim-setup--local-repo-p value))
                      (list :local-repo value)
                    (list key value))))))

(defun helheim-setup--local-repo-p (repo)
  "Return non-nil if REPO is a local filesystem path."
  (and (stringp repo)
       (string-match-p "\\`[/~]" repo)))

;;;; :straight

(helheim-setup-define :straight (package &rest recipe)
  "\(:straight PACKAGE &rest RECIPE)

Install PACKAGE with `straight-use-package'. RECIPE is used as written:
`helheim-package-recipes' applies to `:install' only.
Does nothing unless `helheim-package-manager' is `straight'."
  (if (eq (helheim-setup--package-manager) 'straight)
      `(straight-use-package ',(pcase package
                                 ('nil `(,(helheim-setup-context 'feature)
                                         :type built-in))
                                 ('t (helheim-setup-context 'feature))
                                 (_ (cons package recipe))))
    nil))

;;;; :elpaca

(helheim-setup-define :elpaca (package &rest recipe)
  "\(:elpaca PACKAGE &rest RECIPE)

Install PACKAGE with `elpaca', and run the body of the form only after
Elpaca has processed the package. PACKAGE t means the current feature;
PACKAGE nil installs nothing.
Does nothing unless `helheim-package-manager' is `elpaca'."
  (when (and package
             (eq (helheim-setup--package-manager) 'elpaca))
    (push (cons 'elpaca (cond ((eq package 't)
                               (helheim-setup-context 'feature))
                              (recipe
                               (cons package recipe))
                              (t package)))
          helheim-setup--wrappers))
  nil)

(defun helheim-setup--wrap-elpaca (body)
  "Wrap BODY in an `elpaca' form for the recipes `:elpaca' recorded.
With several recipes the packages are queued as siblings and BODY goes
to the last one: Elpaca runs a queued body only after every package of
the queue has been processed, so BODY sees them all. Nesting the forms
instead would queue the inner package too late."
  (if-let* ((recipes (helheim-setup--requests 'elpaca)))
      (macroexp-progn
       (append (-map (lambda (recipe) `(elpaca ',recipe))
                     (butlast recipes))
               `((elpaca ',(-last-item recipes)
                   ,@(helheim-setup-unprogn body)))))
    body))

;;; :require

(helheim-setup-define :require (feature)
  "\(:require &rest FEATURES)

Require each of FEATURES. A FEATURE of t means the current feature."
  (declare (repeatable t))
  `(require ',(if (eq feature t)
                  (helheim-setup-context 'feature)
                feature)))

;;; :when

(helheim-setup-define :when (condition)
  "\(:when CONDITION)

Eval `helheim-setup' macro body only if CONDITION evaluates to non-nil.
The guard encloses the whole form, package installation included,
wherever in the body `:when' is written. With several `:when' forms the
body is evaluated only if all the conditions hold."
  (declare (debug (form)))
  (push (cons 'when condition)
        helheim-setup--wrappers)
  nil)

(defun helheim-setup--wrap-when (body)
  "Wrap BODY in a `when' form if `:when' recorded any condition."
  (let ((requested (assq 'when helheim-setup--wrappers))
        (conditions (helheim-setup--requests 'when)))
    (if requested
        `(when ,(if (cdr conditions)
                    `(and ,@conditions)
                  (car conditions))
           ,@(helheim-setup-unprogn body))
      body)))

;;; :after

(helheim-setup-define :after (&rest features)
  "\(:after &rest FEATURES)

Evaluate current `helheim-setup' macro body after all the FEATURES will been
loaded. With several `:after' forms the body waits for the features of
all of them."
  (dolist (feature features)
    (unless (helheim-setup--function-symbol-p feature)
      (error "`:after' takes unquoted feature symbols, got %S" feature)))
  (push `(after . ,features) helheim-setup--wrappers)
  nil)

(defun helheim-setup--wrap-after (body)
  "Wrap BODY in a `with-eval-after-load' for each feature `:after' recorded."
  (dolist (feature (reverse (apply #'append (helheim-setup--requests 'after))))
    (setq body `(with-eval-after-load ',feature
                  ,@(helheim-setup-unprogn body))))
  body)

;;; :after-init

(helheim-setup-define :after-init (&rest body)
  "\(:after-init FUNCTION...)
\(:after-init (lambda () ...))
\(:after-init &rest BODY)

Run code once Emacs has started: in `after-init-hook', or in
`elpaca-after-init-hook' if Elpaca is the package manager (that hook
runs when all the queued packages are installed and configured).

The arguments are either function symbols (one or more, each called
with no arguments), or a single lambda, or any number of forms. A
function symbol or a lambda followed by other forms is an error.

Whatever the shape, what is added to the hook is a closure that runs
the code and reports an error as a warning naming the setup form, so
that one failing package does not stop the rest of the hook. To switch
such a function off, list the setup form in `helheim-disabled-packages'."
  (declare (indent 0))
  (let* ((name (helheim-setup-context 'feature))
         (hook (if (eq (helheim-setup--package-manager) 'elpaca)
                   'elpaca-after-init-hook
                 'after-init-hook))
         (functions (-map #'helheim-setup--unquote body))
         (bodies
          (cond ((null body)
                 (error "`:after-init' needs a function or a body"))
                ((-all-p #'helheim-setup--function-symbol-p functions)
                 (-map (lambda (function) `((,function)))
                       functions))
                ((helheim-setup--lambda-form-p (car body))
                 (when (cdr body)
                   (error "`:after-init': a lambda cannot be followed by \
other forms: %S" (cadr body)))
                 `(((funcall ,(car body)))))
                ((symbolp (car functions))
                 (error "`:after-init': the function `%s' cannot be followed \
by forms; wrap everything in a lambda or use only forms" (car functions)))
                (t
                 (helheim-setup--check-keywords body)
                 (list body)))))
    (macroexp-progn
     (-map (lambda (forms)
             `(add-hook ',hook
                        (lambda ()
                          (helheim-setup--protect ,name ":after-init"
                            ,@forms))))
           bodies))))

;;; :after-load

(helheim-setup-define :after-load (&rest body)
  "\(:after-load &rest BODY)

Evaluate BODY after the current feature has been loaded.
An error raised by BODY is reported as a warning naming the setup form."
  (declare (indent 0)
           (debug (setup)))
  (helheim-setup--check-keywords body)
  (let ((name (helheim-setup-context 'feature)))
    `(with-eval-after-load ',name
       (helheim-setup--protect ,name ":after-load" ,@body))))

;;; :defer

(defcustom helheim-initial-deferred-task-timeout (if (daemonp) 0 2.0)
  "Seconds Emacs must be idle after startup before `:defer' bodies start.
With 0 they start as soon as Emacs is idle for the first time.
With nil nothing is deferred: each `:defer' body runs at once, at the
place where it is written."
  :type '(choice (const :tag "Do not defer" nil)
                 (number :tag "Seconds"))
  :group 'helheim-setup)

(defcustom helheim-deferred-task-timeout 0.75
  "Seconds Emacs must be idle before the next `:defer' body is evaluated."
  :type 'number
  :group 'helheim-setup)

(defvar helheim-deferred-tasks nil
  "Queue of functions waiting to be called when Emacs is idle.
Oldest first. Add to it with `helheim-defer'.")

(defvar helheim--deferred-tasks-timer nil
  "The idle timer that will call the next of `helheim-deferred-tasks'.")

(defvar helheim--deferred-tasks-started (and after-init-time t)
  "Non-nil once startup is over and deferred tasks may be scheduled.")

(defun helheim-defer (task)
  "Call the function TASK, with no arguments, when Emacs is idle.
Tasks run one at a time, in the order they were registered: the first
after `helheim-initial-deferred-task-timeout' idle seconds following
startup, the others `helheim-deferred-task-timeout' idle seconds apart.
A task registered after startup (for example from a package installed
during this session) is scheduled the same way. If
`helheim-initial-deferred-task-timeout' is nil, call TASK immediately."
  (declare (indent 0))
  (if (null helheim-initial-deferred-task-timeout)
      (helheim--run-deferred-task task)
    (setq helheim-deferred-tasks (nconc helheim-deferred-tasks (list task)))
    (when helheim--deferred-tasks-started
      (helheim--schedule-deferred-tasks helheim-deferred-task-timeout))))

(helheim-setup-define :defer (&rest body)
  "\(:defer &rest BODY)

Evaluate BODY when Emacs is idle, some time after startup: see
`helheim-defer' and `helheim-initial-deferred-task-timeout'.
An error raised by BODY is reported as a warning naming the setup form."
  (declare (indent 0)
           (debug (setup)))
  (helheim-setup--check-keywords body)
  `(helheim-defer
     (lambda ()
       (helheim-setup--protect ,(helheim-setup-context 'feature) ":defer"
         ,@body))))

(add-hook 'emacs-startup-hook 'helheim-schedule-deferred-tasks 99)

(defun helheim-schedule-deferred-tasks ()
  "Start evaluating `helheim-deferred-tasks'. Runs on `emacs-startup-hook'."
  (setq helheim--deferred-tasks-started t)
  (helheim--schedule-deferred-tasks helheim-initial-deferred-task-timeout))

(defun helheim--schedule-deferred-tasks (delay)
  "Arrange for the next deferred task to run after DELAY idle seconds.
If DELAY is nil, run all the pending tasks now. Do nothing if there is no
task, or if a timer is already waiting."
  (cond ((null helheim-deferred-tasks))
        ((null delay)
         (while helheim-deferred-tasks
           (helheim--run-deferred-task (pop helheim-deferred-tasks))))
        ((timerp helheim--deferred-tasks-timer))
        (t
         (setq helheim--deferred-tasks-timer
               (run-with-idle-timer delay nil
                                    #'helheim--run-next-deferred-task)))))

(defun helheim--run-next-deferred-task ()
  "Run the oldest deferred task and schedule the one after it."
  (setq helheim--deferred-tasks-timer nil)
  (when helheim-deferred-tasks
    (helheim--run-deferred-task (pop helheim-deferred-tasks)))
  (helheim--schedule-deferred-tasks helheim-deferred-task-timeout))

(defun helheim--run-deferred-task (task)
  "Call TASK, turning an error into a warning."
  (condition-case-unless-debug err
      (let ((gc-cons-threshold most-positive-fixnum))
        (funcall task))
    (error
     (helheim-setup-report-error nil "deferred task" err))))

;;; :setopt

(helheim-setup-define :setopt (variable value)
  "\(:setopt &rest [VARIABLE VALUE]...)

Set VARIABLE to VALUE only if the user has not already set it. This macro
is for internal use in Helheim to prevent user settings from being
overwritten by Helheim defaults. Use `setopt' for your custom settings.
See `helheim-setopt' for the exact rules."
  (declare (indent 0)
           (debug (setq))
           (repeatable t))
  (unless (helheim-setup--function-symbol-p variable)
    (error "`:setopt': attempting to set a non-symbol: %S" variable))
  `(helheim-setopt ',variable ,value))

(defun helheim-setopt (variable value)
  "Set the default value of VARIABLE to VALUE, unless the user has set it.
This is how a Helheim module supplies a default: the user's own choice
always wins, whatever the order in which things are loaded. The first
row that matches decides:

  State of VARIABLE                                Action
  -----------------------------------------------  ------------------
  1. set with `setopt', or has a value saved or    keep the user's
     set through Customize                         value
  2. unbound (its library is not loaded yet)       set to VALUE
  3. a loaded user option (`defcustom'):
     a. still at its standard value                set to VALUE
     b. changed, for example with `setq'           keep the user's
                                                   value
  4. a variable defined by Emacs or by a loaded    set to VALUE
     library, but with no standard value: a
     `defvar', or an autoloaded `defcustom'
  5. bound only because the user gave it a value   keep the user's
     with `setq' before its library was loaded     value

In rows 3a and 4 a `setq' made by the user cannot be told apart from the
original value, so it is overwritten: use `setopt' in your init.el, as
row 1 then protects the setting in every case.

VALUE is installed with the option's `custom-set' function if it has
one. Return non-nil if VARIABLE was set."
  (cond
   ;; 1. Explicit user choice: `setopt' records `custom-check-value';
   ;;    Customize records `saved-value' or `customized-value'.
   ((or (get variable 'custom-check-value)
        (get variable 'saved-value)
        (get variable 'customized-value))
    nil)
   ;; 2.
   ((not (default-boundp variable))
    (set-default variable value)
    t)
   ;; 3.
   ((get variable 'standard-value)
    (when (equal (default-value variable)
                 (ignore-errors (custom--standard-value variable)))
      (funcall (or (get variable 'custom-set) #'set-default)
               variable value)
      t))
   ;; 4.
   ((special-variable-p variable)
    (funcall (or (get variable 'custom-set) #'set-default)
             variable value)
    t)
   ;; 5.
   (t nil)))

;;; :hook

(helheim-setup-define :hook (hooks &optional functions)
  "\(:hook HOOKS &optional FUNCTIONS)

Add FUNCTIONS to HOOKS with `add-hook'.

HOOKS is a hook symbol or a list of them. FUNCTIONS is a function symbol,
a list of function symbols, or a lambda form; when omitted it is the mode
of the current feature. With lists every function is added to every hook.

Symbols are normally written unquoted, but a symbol quoted with \\=' or
#\\=' is accepted too, for hooks and functions alike. A hook that is nil
or not a symbol signals an error when the form is expanded."
  (let* ((hooks (let ((unquoted (helheim-setup--unquote hooks)))
                  (if (listp unquoted)
                      (-map #'helheim-setup--unquote unquoted)
                    (list unquoted))))
         (functions (or functions (helheim-setup-context 'mode)))
         (functions
          (cond ((helheim-setup--lambda-form-p functions)
                 (list functions))
                ((let ((unquoted (helheim-setup--unquote functions)))
                   (cond ((helheim-setup--function-symbol-p unquoted)
                          (list unquoted))
                         ((and unquoted (proper-list-p unquoted))
                          (-map (lambda (function)
                                  (if (helheim-setup--lambda-form-p function)
                                      function
                                    (helheim-setup--unquote function)))
                                unquoted)))))
                (t
                 (error "`:hook': FUNCTIONS must be a symbol, a list of symbols \
or a lambda, got %S" functions))))
         bindings)
    (unless hooks
      (error "`:hook': no hook given"))
    (dolist (hook hooks)
      (unless (helheim-setup--function-symbol-p hook)
        (error "`:hook': a hook must be a non-nil symbol, got %S" hook)))
    ;; Turn each function into the expression `add-hook' receives.
    (setq functions
          (-map (lambda (function)
                  (cond ((helheim-setup--function-symbol-p function)
                         `',function)
                        ((not (helheim-setup--lambda-form-p function))
                         (error "`:hook': a function must be a symbol or \
a lambda, got %S" function))
                        ;; One lambda, several hooks: create the closure once.
                        ((cdr hooks)
                         (let ((var (make-symbol "fun")))
                           (push (list var function) bindings)
                           var))
                        (t function)))
                functions))
    (let ((forms (-map (-lambda ((hook function))
                         `(add-hook ',hook ,function))
                       (-table-flat #'list hooks functions))))
      (if bindings
          `(let ,(nreverse bindings) ,@forms)
        (macroexp-progn forms)))))

;;; :treesit

(helheim-setup-define :treesit (language &rest recipe)
  "\(:treesit LANGUAGE URL [KEYWORD VALUE]...)

Register the source of the tree-sitter grammar for LANGUAGE, unless
`treesit-language-source-alist' already has one. The RECIPE, that is URL
and the keywords after it, follows the
`treesit-language-source-alist' keywords syntax introduced in Emacs 31:

    (URL [KEYWORD VALUE]...)

RECIPE keywords:

  `:revision'       The Git tag or branch of the desired version, defaulting
                  to the latest default branch.

  `:commit'         If non-nil, checkout this commit hash after cloning the repo.
                  COMMIT has precedence over REVISION if both are non-nil.

  `:source-dir'     Relative subdirectory in the repository in which the
                  grammar's parser.c file resides, defaulting to \"src\".

  `:copy-queries'   When non-nil specifies whether to copy the files in the
                  \"queries\" directory from the source directory to the
                  installation directory.

  `:cc'             C compiler, default is \"cc\"

  `:c++'            C++ compiler, default is \"c++\""
  (declare (indent defun))
  (let ((recipe (if (< emacs-major-version 31)
                    (-let [(url . (&plist :revision :source-dir :cc :c++)) recipe]
                      (list url revision source-dir cc c++))
                  recipe)))
    `(with-eval-after-load 'treesit
       (cl-symbol-macrolet ((val (alist-get ',language treesit-language-source-alist)))
         (unless val
           (setf val (list ,@recipe)))))))

;;; :keymap

(helheim-setup-define :keymap (keymap &rest body)
  "\(:keymap KEYMAP &rest BODY)

Use KEYMAP for all nested `:bind' and `:unbind' forms. KEYMAP is an
unquoted keymap symbol, or an unquoted list of them. When a list is
given, every nested `:bind' / `:unbind' binds into every map named.

BODY is expanded once, not once per map: the fan-out over the maps lives
in `:bind' / `:unbind' themselves. Imperative Lisp in BODY is therefore
emitted once, whatever KEYMAP names."
  (declare (indent 1)
           (debug (sexp setup)))
  (let ((maps (ensure-list keymap)))
    (unless (-all-p #'symbolp maps)
      (error "`:keymap' takes a symbol or a list of them, got %S" keymap))
    (helheim-setup--expand body `((keymap . ,maps)))))

;;; :bind

(helheim-setup-define :bind (&rest args)
  "\(:bind [:state STATE] &rest [KEY DEFINITION]...)

Bind KEYs to DEFINITIONs in current keymap.
See `hel-keymap-set' for arguments.

When the enclosing `:keymap' named several maps, this is where the
fan-out happens: one `hel-keymap-set' call per map."
  (declare (indent defun))
  (-let [((&plist :state) . bindings) (helheim-setup--split-keyword-args args '(:state) :bind)]
    (cl-loop for key in-ref bindings by #'cddr
             when (vectorp key)
             do (setf key (key-description key)))
    (macroexp-progn
     (-map (lambda (map)
             `(hel-keymap-set ,map
                ,@(if state `(:state ',(helheim-setup--unquote state)))
                ,@bindings))
           (ensure-list (helheim-setup-context 'keymap))))))

(helheim-setup-define :unbind (&rest args)
  "\(:unbind [:state STATE] &rest KEYS)

Remove KEYS bindings from current keymap.

STATE is an optional keyword argument that specifies the Hel state.
Can be a symbol or list of symbols."
  (declare (indent defun))
  (-let [((&plist :state) . keys) (helheim-setup--split-keyword-args args '(:state) :unbind)]
    (macroexp-progn
     (-map (lambda (map)
             `(hel-keymap-set ,map
                ,@(if state `(:state ',(helheim-setup--unquote state)))
                ,@(-mapcat (lambda (key)
                             (when (vectorp key)
                               (setq key (key-description key)))
                             (list key nil))
                           keys)))
           (ensure-list (helheim-setup-context 'keymap))))))

;;; :global-bind

(helheim-setup-define :global-bind (&rest args)
  "\(:global-bind [:state STATE] &rest [KEY DEFINITION]...)

Bind KEYs to DEFINITIONs in the global keymap.

STATE is an optional keyword argument that specifies the Hel state in which the
keybindings will be active. Can be a symbol or list of symbols."
  (declare (indent defun))
  (-let [((&plist :state) . bindings) (helheim-setup--split-keyword-args args '(:state) :global-bind)]
    (cl-loop for key in-ref bindings by #'cddr
             when (vectorp key)
             do (setf key (key-description key)))
    `(hel-keymap-global-set
       ,@(if state `(:state ',(helheim-setup--unquote state)))
       ,@bindings)))

(helheim-setup-define :global-unbind (&rest args)
  "\(:global-unbind [:state STATE] &rest KEYS)

Remove KEYS bindings from the global keymap.

STATE is an optional keyword argument that specifies the Hel state.
Can be a symbol or list of symbols."
  (declare (indent defun))
  (-let [((&plist :state) . keys) (helheim-setup--split-keyword-args args '(:state) :global-unbind)]
    `(hel-keymap-global-set
       ,@(if state `(:state ',(helheim-setup--unquote state)))
       ,@(-mapcat (lambda (key)
                    (when (vectorp key)
                      (setq key (key-description key)))
                    (list key nil))
                  keys))))

;;; :initial-state

(helheim-setup-define :initial-state (mode state)
  "\(:initial-state MODE STATE)

Start major MODE in the Hel STATE.

Spelled and behaving exactly as in `hel-collection-setup', so a form
can be moved between hel-collection and Helheim unchanged."
  (declare (indent defun)
           (debug (sexp sexp)))
  `(hel-set-initial-state ',(helheim-setup--unquote mode)
                          ',(helheim-setup--unquote state)))

;;; :blackout

(helheim-setup-define :blackout (&rest args)
  "\(:blackout &rest ARGS)

Do not display MODE in the mode line.

    \(helheim-setup foo
      (:blackout t))                   =>  \(blackout 'foo-mode nil)

    \(helheim-setup foo
      (:blackout \" Foo\"))              =>  \(blackout 'foo-mode \" Foo\")

    \(helheim-setup foo
      \(:blackout \(foo-mode . \" Foo\"))  =>  \(blackout 'foo-mode \" Foo\")"
  (or args (setq args '(t)))
  `(with-eval-after-load ',(helheim-setup-context 'feature)
     ,@(cl-loop for arg in args
                collect (pcase arg
                          ('t
                           `(blackout ',(helheim-setup-context 'mode)))
                          ((and (pred symbolp) mode)
                           `(blackout ',mode))
                          ((and (pred stringp) replacement)
                           `(blackout ',(helheim-setup-context 'mode) ,replacement))
                          (`(,mode . ,replacement)
                           `(blackout ',mode ,replacement))))))

;;; :command

(helheim-setup-define :command (command)
  "\(:command &rest COMMANDS)

Autoload COMMAND from the current feature."
  (declare (repeatable t))
  `(autoload ',(helheim-setup--unquote command)
     ,(format "%s" (helheim-setup-context 'feature))
     nil t))

;;; :mode

(helheim-setup-define :mode (cons-cell)
  "\(:mode &rest CONS-CELLS)

Add CONS-CELL to `auto-mode-alist'."
  (declare (debug (form))
           (repeatable t))
  `(add-to-list 'auto-mode-alist ',cons-cell))

;;; .
(provide 'helheim-setup)
;;; helheim-setup.el ends here
