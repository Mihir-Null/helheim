;;; helheim-org-tasks.el          -*- lexical-binding: t; no-byte-compile: t -*-
;;; Commentary:
;;
;; Task dependencies with https://www.nongnu.org/org-edna-el/ and a
;; board view of tasks by state built from the native Org agenda.
;;
;; Dependencies are stored in native Org properties:
;;
;;   :BLOCKER: ids("20250322T131856") !done?        ; can't be DONE before that task
;;   :TRIGGER: ids("20250322T131856") todo!("NEXT") ; when DONE, set that task NEXT
;;
;; Org itself respects BLOCKER: `org-todo' refuses to mark a blocked task
;; DONE and the agenda dims blocked tasks (`org-agenda-dim-blocked-tasks').
;;
;;; Keybindings

(defvar-keymap helheim-org-tasks-dependencies-map
  :prefix 'helheim-org-tasks-dependencies-map
  "b"  '("add blocker (prerequisite)" . helheim-org-tasks-add-blocker)
  "t"  '("add trigger" . helheim-org-tasks-add-trigger)
  "p"  '("show prerequisites" . helheim-org-tasks-blockers)
  "d"  '("show dependents" . helheim-org-tasks-dependents)
  "e"  '("edit blockers and triggers" . helheim-org-tasks-edit)
  "k"  '("board: tasks by state" . helheim-org-tasks-board)
  "c"  '("column view with dependencies" . helheim-org-tasks-columns)
  "?"  '("menu" . helheim-org-tasks-menu))

(setup org
  (with-eval-after-load 'org-keys
    (require 'helheim-org-keys)
    ;; ",n" is `helheim-org-node-map'.  Bind into that map, not into
    ;; `org-mode-map': helheim-org-keys binds ",n" itself, after this
    ;; form when this module is loaded first, which would replace a
    ;; ",n d" set on `org-mode-map'.
    (:keymap helheim-org-node-map
      (:bind
        "d"  '("dependencies" . helheim-org-tasks-dependencies-map)))))

;; helheim-org-keys unbinds "," (`org-agenda-priority') in the agenda.
;; Register this form only once helheim-org-keys has registered its own,
;; so ", d" is bound after that and "," is a prefix by then.
(with-eval-after-load 'helheim-org-keys
  (setup org-agenda
    (:after-load
      (:keymap org-agenda-mode-map
        (:bind
          ", d"  '("dependencies" . helheim-org-tasks-dependencies-map))))))

;;; Customization

(defcustom helheim-org-tasks-columns-format
  "%50ITEM %TODO %PRIORITY %BLOCKER %TRIGGER %TAGS"
  "Column view format used by `helheim-org-tasks-columns'.
A COLUMNS property or #+columns: keyword in the file takes precedence,
and so does `org-columns-default-format-for-agenda' in the agenda.
See Info node `(org) Column attributes'."
  :type 'string
  :group 'helheim)

;;; Config

(setup org-edna
  (:install t)
  (:after org)
  (:require t)
  (org-edna-mode))

;; Agenda views: "C-c n a b" — blocked tasks, "C-c n a B" — actionable ones.
(setup org-agenda
  (:after-load
    (dolist (cmd '(("b" "Blocked tasks" alltodo ""
                    ((org-agenda-overriding-header "Blocked tasks")
                     (org-agenda-dim-blocked-tasks nil)
                     (org-agenda-skip-function
                      #'helheim-org-tasks-skip-unless-blocked)))
                   ("B" "Actionable tasks (not blocked)" alltodo ""
                    ((org-agenda-overriding-header "Actionable tasks")
                     (org-agenda-skip-function
                      #'helheim-org-tasks-skip-if-blocked)))))
      (unless (assoc (car cmd) org-agenda-custom-commands)
        (add-to-list 'org-agenda-custom-commands cmd t)))))

;;; .
(provide 'helheim-org-tasks)
;;; helheim-org-tasks.el ends here
