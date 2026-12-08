;;; helheim-org-tasks-lib.el -*- lexical-binding: t -*-
;;; Commentary:
;;
;; Commands to link Org tasks with org-edna BLOCKER / TRIGGER properties
;; and to inspect those links. Only org-edna's public API is used: its
;; string parser and its `org-edna-finder/*' functions.
;;
;;; Code:

(require 'dash)
(require 'org)
(require 'org-id)
(require 'transient)
(require 'org-edna)

(defvar org-agenda-custom-commands)
(defvar org-columns-default-format)   ; org-colview, loaded later by `org-columns'
(declare-function org-get-at-bol "org-agenda")
(declare-function org-agenda-goto "org-agenda")
(declare-function org-get-agenda-file-buffer "org")

;;; Edna forms (pure functions)

(defun helheim-org-tasks--append-form (form addition)
  "Return Edna FORM string followed by ADDITION, a new finder scope."
  (string-trim (concat (or form "") " " addition)))

(defun helheim-org-tasks--finder-forms (form)
  "Return the finder forms of Edna FORM string as (FUNCTION . ARGS).
Conditions, actions and control keywords are skipped."
  (let ((pos 0) finders)
    (while (and form (< pos (length (string-trim-right form))))
      (pcase-let* ((`(,sexp ,next) (org-edna-parse-string-form form pos))
                   (`(,_mod . ,key) (org-edna-break-modifier (car sexp)))
                   (fn (intern (format "org-edna-finder/%s" key))))
        (when (fboundp fn)
          (push (cons fn (cdr sexp)) finders))
        (setq pos next)))
    (nreverse finders)))

(defun helheim-org-tasks--add-blocker-form (form id)
  "Return Edna FORM string with the task ID added as a prerequisite.
The ID gets its own scope, ids(\"ID\") !done?, appended to FORM, so it
does not join the targets or the condition of an existing scope (an if
test, a consider(), a non-default condition). The ID is quoted: org-edna
reads an unquoted ID that is not shaped like a UUID (Org's `ts' IDs,
custom IDs) as a symbol, and ids() then fails, which counts as blocked
forever. Return FORM unchanged if an ids() finder in it has ID already."
  (if (--some (and (eq (car it) 'org-edna-finder/ids)
                   (member id (--map (format "%s" it) (cdr it))))
              (helheim-org-tasks--finder-forms form))
      form
    (helheim-org-tasks--append-form form (format "ids(%S) !done?" id))))

;;; Entries

(defun helheim-org-tasks--entry-marker ()
  "Return marker to the heading of the task at point.
Works in Org buffers and in the agenda."
  (if (derived-mode-p 'org-agenda-mode)
      (or (org-get-at-bol 'org-hd-marker)
          (user-error "No task on this line"))
    (save-excursion
      (org-back-to-heading t)
      (point-marker))))

(defun helheim-org-tasks--format-entry ()
  "Return a one-line description of the Org entry at point."
  (let ((state (org-get-todo-state))
        ;; No outline-path cache: it is one global alist keyed by buffer
        ;; position, valid only for a single buffer walked in order.
        (path (org-get-outline-path t))
        (file (buffer-file-name (buffer-base-buffer))))
    (concat (if state (concat state " ") "")
            (string-join path " › ")
            (if file
                (propertize (concat "  " (file-name-nondirectory file))
                            'face 'shadow)
              ""))))

(defun helheim-org-tasks--files ()
  "Files to search for tasks: the current one and `org-agenda-files'."
  (let ((current (buffer-file-name (buffer-base-buffer))))
    (->> (org-agenda-files t)
         (cons current)
         (-non-nil)
         (-map #'expand-file-name)
         (-uniq)
         (-filter #'file-exists-p))))

(defun helheim-org-tasks--candidates (&optional exclude)
  "Return an alist (DESCRIPTION . MARKER) of not-done tasks.
Tasks are searched in `helheim-org-tasks--files'. The entry at the marker
EXCLUDE is left out."
  (let ((files (helheim-org-tasks--files)))
    (->> (org-map-entries (lambda ()
                            (cons (helheim-org-tasks--format-entry)
                                  (point-marker)))
                          "/!" files)
         (-remove (-lambda ((_ . m))
                    (and exclude
                         (eq (marker-buffer m) (marker-buffer exclude))
                         (= m exclude)))))))

(defun helheim-org-tasks--uniquify (candidates)
  "Return CANDIDATES, an alist (DESCRIPTION . MARKER), with unique keys.
A line number is appended to each DESCRIPTION that occurs more than once,
so that two tasks with the same outline path in the same file can be told
apart and the chosen one is the one linked."
  (let ((counts (-frequencies (-map #'car candidates))))
    (--map (if (> (cdr (assoc (car it) counts)) 1)
               (cons (concat (car it)
                             (propertize
                              (format ":%d" (org-with-point-at (cdr it)
                                              (line-number-at-pos nil t)))
                              'face 'shadow))
                     (cdr it))
             it)
           candidates)))

(defun helheim-org-tasks--read (prompt candidates)
  "Read one of CANDIDATES, an alist (DESCRIPTION . MARKER), with PROMPT.
Return the marker."
  (unless candidates
    (user-error "No tasks found"))
  (let* ((candidates (helheim-org-tasks--uniquify candidates))
         (choice (completing-read prompt candidates nil t)))
    (cdr (assoc choice candidates))))

(defun helheim-org-tasks--goto (marker)
  "Display the Org entry at MARKER."
  (pop-to-buffer-same-window (marker-buffer marker))
  (goto-char marker)
  (org-fold-show-context 'link-search))

;;; Linking commands

;;;###autoload
(defun helheim-org-tasks-add-blocker (target)
  "Make the task TARGET a prerequisite of the task at point.
The task at point can not be marked as done until TARGET is done.
TARGET gets an ID if it has none. An ids(\"ID\") !done? form is
appended to the BLOCKER property of the task at point."
  (interactive
   (list (helheim-org-tasks--read
          "Blocked by: " (helheim-org-tasks--candidates
                          (helheim-org-tasks--entry-marker)))))
  (let ((id (org-with-point-at target (org-id-get-create)))
        (entry (helheim-org-tasks--entry-marker)))
    (org-with-point-at entry
      (org-entry-put nil "BLOCKER"
                     (helheim-org-tasks--add-blocker-form
                      (org-entry-get nil "BLOCKER") id)))
    (message "Blocked by: %s"
             (org-with-point-at target (org-get-heading t t t t)))))

;;;###autoload
(defun helheim-org-tasks-add-trigger (target state)
  "When the task at point is done, set task TARGET to STATE.
TARGET gets an ID if it has none. An ids(\"ID\") todo!(\"STATE\") form
is appended to the TRIGGER property of the task at point."
  (interactive
   (let* ((target (helheim-org-tasks--read
                   "When done, change task: "
                   (helheim-org-tasks--candidates
                    (helheim-org-tasks--entry-marker))))
          (keywords (org-with-point-at target org-todo-keywords-1)))
     (list target
           (completing-read "To state: " keywords nil t nil nil
                            (or (car (member "NEXT" keywords))
                                (car keywords))))))
  (when (string-empty-p state)
    (user-error "No state chosen"))
  (let ((id (org-with-point-at target (org-id-get-create)))
        (entry (helheim-org-tasks--entry-marker)))
    (org-with-point-at entry
      (org-entry-put nil "TRIGGER"
                     (helheim-org-tasks--append-form
                      (org-entry-get nil "TRIGGER")
                      (format "ids(%S) todo!(%S)" id state))))))

;;;###autoload
(defun helheim-org-tasks-edit ()
  "Edit the BLOCKER and TRIGGER properties of the task at point.
Like `org-edna-edit', but also works in the agenda: the task is shown in
another window first, because `org-edna-edit-finish' writes to the
buffer of the window that was selected."
  (interactive)
  (when (derived-mode-p 'org-agenda-mode)
    (helheim-org-tasks--entry-marker)   ; signal on a line without a task
    (org-agenda-goto))
  (org-edna-edit))

;;; Inspection commands

(defun helheim-org-tasks--blocker-targets (&optional pom)
  "Return the entries the BLOCKER property at POM refers to.
POM defaults to point. Return (MARKERS . MISSING): MARKERS are the
entries found, blocking or already done; MISSING describes the ids()
IDs that match no entry and the finders that signal an error."
  (org-with-point-at (or pom (point))
    (org-back-to-heading t)
    (let ((form (org-entry-get nil "BLOCKER" org-edna-use-inheritance))
          markers missing)
      (pcase-dolist (`(,fn . ,args) (helheim-org-tasks--finder-forms form))
        (condition-case err
            (let ((found (save-excursion (apply fn args))))
              (if (eq fn 'org-edna-finder/ids)
                  (--each (-zip-pair args found)
                    (if (cdr it)
                        (push (cdr it) markers)
                      (push (format "%s" (car it)) missing)))
                (setq markers (append (reverse (-non-nil found)) markers))))
          (error
           (push (format "%s: %s" (string-remove-prefix
                                   "org-edna-finder/" (symbol-name fn))
                         (error-message-string err))
                 missing))))
      (cons (-uniq (nreverse markers)) (nreverse missing)))))

;;;###autoload
(defun helheim-org-tasks-blockers ()
  "Show the prerequisites of the task at point and jump to the chosen one.
Lists every entry its BLOCKER property refers to, done or not. IDs that
match no entry are reported."
  (interactive)
  (pcase-let* ((`(,markers . ,missing) (helheim-org-tasks--blocker-targets
                                        (helheim-org-tasks--entry-marker)))
               (note (when missing
                       (format "Not found or invalid: %s"
                               (string-join missing ", ")))))
    (unless markers
      (user-error (or note "This task has no prerequisites")))
    (when note (message "%s" note))
    (helheim-org-tasks--goto
     (helheim-org-tasks--read
      (format "Prerequisite%s: " (if missing
                                     (format " (%d not found)" (length missing))
                                   ""))
      (--map (cons (org-with-point-at it (helheim-org-tasks--format-entry))
                   it)
             markers)))))

;;;###autoload
(defun helheim-org-tasks-dependents ()
  "Show the tasks the task at point blocks and jump to the chosen one.
These are the tasks whose BLOCKER property refers to its ID."
  (interactive)
  (let* ((id (or (org-with-point-at (helheim-org-tasks--entry-marker)
                   (org-id-get))
                 (user-error "Nothing depends on this task: it has no ID")))
         (match (format "BLOCKER={\\_<%s\\_>}" (regexp-quote id)))
         (candidates (org-map-entries
                      (lambda () (cons (helheim-org-tasks--format-entry)
                                       (point-marker)))
                      match (helheim-org-tasks--files))))
    (unless candidates
      (user-error "Nothing depends on this task"))
    (helheim-org-tasks--goto
     (helheim-org-tasks--read "Blocks: " candidates))))

;;; Agenda

;;;###autoload
(defun helheim-org-tasks-skip-unless-blocked ()
  "Agenda skip function: keep only blocked tasks."
  (unless (org-entry-blocked-p)
    (or (outline-next-heading) (point-max))))

;;;###autoload
(defun helheim-org-tasks-skip-if-blocked ()
  "Agenda skip function: keep only tasks that are not blocked."
  (when (org-entry-blocked-p)
    (or (outline-next-heading) (point-max))))

;;; Board

(defun helheim-org-tasks--board-states (&optional keywords)
  "Return the not-done TODO states of KEYWORDS, in order, without duplicates.
KEYWORDS has the shape of `org-todo-keywords' and defaults to it. Fast
access keys and logging flags like \"TODO(t)\" or \"WAIT(w@/!)\" are
removed. In a sequence without \"|\" the last keyword is the done one."
  (->> (or keywords org-todo-keywords)
       (-mapcat (lambda (seq)
                  (let ((kws (cdr seq)))
                    (if (member "|" kws)
                        (--take-while (not (equal it "|")) kws)
                      (butlast kws)))))
       (--map (replace-regexp-in-string "(.*)\\'" "" it))
       (-uniq)))

(defun helheim-org-tasks--agenda-board-states ()
  "Return the not-done TODO states used by `org-agenda-files'.
States of `org-todo-keywords' come first, in order, then those that only
a file's #+TODO: line defines."
  (->> (org-agenda-files t)
       (--mapcat (with-current-buffer (org-get-agenda-file-buffer it)
                   org-not-done-keywords))
       (append (helheim-org-tasks--board-states))
       (-uniq)))

(defvar helheim-org-tasks-columns-format)

;;;###autoload
(defun helheim-org-tasks-board ()
  "Show not-done tasks of `org-agenda-files' grouped by TODO state.
One agenda block per state, in `org-todo-keywords' order, then the states
that only a file's #+TODO: line defines. Change a task's state with
`org-agenda-todo' (\"t\") and refresh the board."
  (interactive)
  (require 'org-agenda)
  (let ((org-agenda-custom-commands
         `(("k" "Board"
            ,(--map `(todo ,it ((org-agenda-overriding-header ,it)))
                    (helheim-org-tasks--agenda-board-states))
            ((org-agenda-dim-blocked-tasks t))))))
    (org-agenda nil "k")))

;;;###autoload
(defun helheim-org-tasks-columns ()
  "Column view of the tasks in this buffer (or agenda) with their dependencies.
In an Org buffer the view covers the whole buffer, not only the subtree
at point. Uses `helheim-org-tasks-columns-format' unless the file defines
its own COLUMNS."
  (interactive)
  (let ((org-columns-default-format helheim-org-tasks-columns-format))
    (if (derived-mode-p 'org-agenda-mode)
        (org-agenda-columns)
      (org-columns t))))

;;; Menu

(defun helheim-org-tasks-agenda-blocked ()
  "Agenda of blocked tasks (\"C-c n a b\")."
  (interactive)
  (org-agenda nil "b"))

(defun helheim-org-tasks-agenda-actionable ()
  "Agenda of actionable tasks, the ones not blocked (\"C-c n a B\")."
  (interactive)
  (org-agenda nil "B"))

;; The keys repeat those of `helheim-org-tasks-dependencies-map', so the
;; menu also teaches them.
;;;###autoload (autoload 'helheim-org-tasks-menu "helheim-org-tasks-lib" nil t)
(transient-define-prefix helheim-org-tasks-menu ()
  "Menu of task dependency commands: link, inspect and view."
  [["Link"
    ("b" "add blocker (prerequisite)" helheim-org-tasks-add-blocker)
    ("t" "add trigger" helheim-org-tasks-add-trigger)
    ("e" "edit blockers and triggers" helheim-org-tasks-edit)]
   ["Inspect"
    ("p" "show prerequisites" helheim-org-tasks-blockers)
    ("d" "show dependents" helheim-org-tasks-dependents)]
   ["View"
    ("k" "board: tasks by state" helheim-org-tasks-board)
    ("c" "column view" helheim-org-tasks-columns)
    ("a" "agenda: blocked" helheim-org-tasks-agenda-blocked)
    ("A" "agenda: actionable" helheim-org-tasks-agenda-actionable)]])

;;; .
(provide 'helheim-org-tasks '(lib))
;;; helheim-org-tasks-lib.el ends here
