;;; org-kb-conflicts.el --- Warn about Syncthing conflict copies of Org files  -*- lexical-binding: t -*-

;; Proposed addition for emacs-conf (not wired in).  Syncthing keeps one version of a
;; file active and renames the other to NAME.sync-conflict-DATE-TIME-DEVICE.EXT.  The
;; losing edits are not lost, but they vanish from the agenda until recovered.  This
;; makes the situation visible without opening the Syncthing UI.
;;
;; Usage:
;;   (require 'org-kb-conflicts)
;;   (setq org-kb-conflicts-dirs '("~/notes" "~/org-kb"))
;;   (org-kb-conflicts-mode 1)

(require 'cl-lib)

(defgroup org-kb-conflicts nil "Syncthing conflict warnings." :group 'org)

(defcustom org-kb-conflicts-dirs nil
  "Directories to scan (recursively) for Syncthing conflict copies."
  :type '(repeat directory))

(defcustom org-kb-conflicts-interval 600
  "Seconds between background checks."
  :type 'integer)

(defvar org-kb-conflicts--timer nil)
(defvar org-kb-conflicts--last nil "Conflict copies seen at the last check.")

(defun org-kb-conflicts--active-file (copy)
  "Return the active file COPY was split from, or nil."
  (when (string-match "\\`\\(.*\\)\\.sync-conflict-[^./]*\\(\\..*\\)?\\'" copy)
    (concat (match-string 1 copy) (or (match-string 2 copy) ""))))

(defun org-kb-conflicts-find ()
  "List conflict copies of Org files under `org-kb-conflicts-dirs'."
  (cl-loop for dir in org-kb-conflicts-dirs
           when (file-directory-p dir)
           append (directory-files-recursively
                   (expand-file-name dir) "\\.sync-conflict-.*\\.org\\'" nil
                   (lambda (d) (not (string-match-p "/\\.\\(stversions\\|git\\|stfolder\\)\\'" d))))))

(defun org-kb-conflicts-ediff (copy)
  "Compare conflict COPY with its active file."
  (let ((active (org-kb-conflicts--active-file copy)))
    (if (and active (file-exists-p active))
        (ediff-files active copy)
      (find-file copy))))

;;;###autoload
(defun org-kb-conflicts-check (&optional quiet)
  "Show a warning buffer when conflict copies exist.  With QUIET, only warn on new ones."
  (interactive)
  (let* ((found (org-kb-conflicts-find))
         (new (cl-set-difference found org-kb-conflicts--last :test #'equal)))
    (setq org-kb-conflicts--last found)
    (cond
     ((null found) (unless quiet (message "No Syncthing conflict copies.")))
     ((or (not quiet) new)
      (let ((buf (get-buffer-create "*Org sync conflicts*")))
        (with-current-buffer buf
          (let ((inhibit-read-only t))
            (erase-buffer)
            (insert "Syncthing kept one version of these files and set the other aside.\n"
                    "Edits in the set-aside copy are NOT in your agenda yet.\n"
                    "RET on a line: compare with ediff, copy over what you need, delete the copy.\n\n")
            (dolist (c found)
              (insert-text-button
               (abbreviate-file-name c)
               'action (lambda (_) (org-kb-conflicts-ediff c))
               'follow-link t)
              (insert "\n")))
          (special-mode))
        (display-buffer buf)
        (display-warning 'org-kb (format "%d Org sync conflict(s); see *Org sync conflicts*" (length found))))))
    found))

;;;###autoload
(define-minor-mode org-kb-conflicts-mode
  "Periodically warn about Syncthing conflict copies of Org files."
  :global t
  (when org-kb-conflicts--timer (cancel-timer org-kb-conflicts--timer) (setq org-kb-conflicts--timer nil))
  (when org-kb-conflicts-mode
    (setq org-kb-conflicts--timer
          (run-with-timer 30 org-kb-conflicts-interval #'org-kb-conflicts-check t))))

(provide 'org-kb-conflicts)
;;; org-kb-conflicts.el ends here
