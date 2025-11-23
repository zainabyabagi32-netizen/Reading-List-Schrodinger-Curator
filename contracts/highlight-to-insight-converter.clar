;; highlight-to-insight-converter
;;
;; A contract that models how raw reading highlights slowly turn into
;; usable insights. Each highlight is owned by a reader (principal),
;; attached to a logical `book-id`, and given an `insight-score`.
;;
;; Design goals:
;; - No traits and no cross-contract calls.
;; - Simple, explicit state.
;; - Helpers to aggregate insight at the book level.

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;; constants
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;

(define-constant ERR-HIGHLIGHT-NOT-FOUND u100)
(define-constant ERR-UNAUTHORIZED         u101)
(define-constant ERR-SCORE-OUT-OF-RANGE  u102)

(define-constant MAX-HIGHLIGHT-BYTES u256)
(define-constant MAX-INSIGHT-SCORE   u100)

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;; data vars
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;

;; Global monotonically increasing identifier for highlights.
(define-data-var next-highlight-id uint u1)

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;; maps
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;

;; Primary storage for highlights.
;; Keyed by a globally unique numeric identifier.
(define-map highlights
  ((id uint))
  ((book-id uint)
   (owner principal)
   (text (buff MAX-HIGHLIGHT-BYTES))
   (insight-score uint)
   (archived bool)))

;; Aggregated stats per (book-id, owner).
;; Maintained incrementally so that we never need to iterate highlights.
(define-map book-insight-stats
  ((book-id uint) (owner principal))
  ((total-score uint)
   (active-count uint)
   (archived-count uint)))

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;; helpers
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;

(define-read-only (err-highlight-not-found)
  (err ERR-HIGHLIGHT-NOT-FOUND))

(define-read-only (err-unauthorized)
  (err ERR-UNAUTHORIZED))

(define-read-only (err-score-out-of-range)
  (err ERR-SCORE-OUT-OF-RANGE))

;; Internal: ensure a score is within [0, MAX-INSIGHT-SCORE].
(define-private (assert-valid-score (score uint))
  (if (> score MAX-INSIGHT-SCORE)
      (unwrap-panic (err-score-out-of-range))
      true))

;; Internal: incrementally update stats when a new highlight is added.
(define-private (update-stats-on-add
    (book-id uint)
    (owner principal)
    (delta-score uint))
  (let ((existing (map-get? book-insight-stats { book-id: book-id, owner: owner })))
    (match existing
      stats
        (let (
              (new-total   (+ (get total-score stats)   delta-score))
              (new-active  (+ (get active-count stats)  u1))
              (archived    (get archived-count stats)))
          (map-set book-insight-stats
            { book-id: book-id, owner: owner }
            { total-score:    new-total
              active-count:   new-active
              archived-count: archived }))
      none
        (map-insert book-insight-stats
          { book-id: book-id, owner: owner }
          { total-score:    delta-score
            active-count:   u1
            archived-count: u0 })))
  true)

;; Internal: update stats when an insight score changes.
(define-private (update-stats-on-score-change
    (book-id uint)
    (owner principal)
    (old-score uint)
    (new-score uint))
  (let ((maybe-stats (map-get? book-insight-stats { book-id: book-id, owner: owner })))
    (match maybe-stats
      stats
        (let (
              (current-total (get total-score stats))
              (active       (get active-count stats))
              (archived     (get archived-count stats))
              (reduced      (- current-total old-score))
              (adjusted     (+ reduced new-score)))
          (map-set book-insight-stats
            { book-id: book-id, owner: owner }
            { total-score:    adjusted
              active-count:   active
              archived-count: archived }))
      none
        ;; If stats were missing, recreate a minimal consistent row.
        (map-insert book-insight-stats
          { book-id: book-id, owner: owner }
          { total-score:    new-score
            active-count:   u1
            archived-count: u0 })))
  true)

;; Internal: update stats when a highlight is archived.
(define-private (update-stats-on-archive
    (book-id uint)
    (owner principal))
  (let ((maybe-stats (map-get? book-insight-stats { book-id: book-id, owner: owner })))
    (match maybe-stats
      stats
        (let (
              (active      (get active-count stats))
              (archived    (get archived-count stats))
              (new-active  (if (> active u0) (- active u1) u0))
              (new-arch    (+ archived u1)))
          (map-set book-insight-stats
            { book-id: book-id, owner: owner }
            { total-score:    (get total-score stats)
              active-count:   new-active
              archived-count: new-arch }))
      none
        ;; Nothing to update.
        false))
  true)

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;; public functions
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;

;; Add a new highlight for the calling principal.
;; Returns the newly assigned highlight id.
(define-public (add-highlight
    (book-id uint)
    (text (buff MAX-HIGHLIGHT-BYTES))
    (insight-score uint))
  (begin
    (assert-valid-score insight-score)
    (let (
          (owner tx-sender)
          (id    (var-get next-highlight-id)))
      (begin
        (var-set next-highlight-id (+ id u1))
        (map-insert highlights
          { id: id }
          { book-id:       book-id
            owner:         owner
            text:          text
            insight-score: insight-score
            archived:      false })
        (update-stats-on-add book-id owner insight-score)
        (ok id))))

;; Update only the numeric insight score of an existing highlight.
(define-public (update-insight-score
    (highlight-id uint)
    (new-score uint))
  (begin
    (assert-valid-score new-score)
    (let ((maybe-h (map-get? highlights { id: highlight-id })))
      (match maybe-h
        highlight
          (let ((owner (get owner highlight)))
            (if (is-eq owner tx-sender)
                (let ((book-id   (get book-id highlight))
                      (old-score (get insight-score highlight)))
                  (begin
                    (map-set highlights
                      { id: highlight-id }
                      { book-id:       book-id
                        owner:         owner
                        text:          (get text highlight)
                        insight-score: new-score
                        archived:      (get archived highlight) })
                    (update-stats-on-score-change
                      book-id owner old-score new-score)
                    (ok true)))
                (err ERR-UNAUTHORIZED)))
        none (err ERR-HIGHLIGHT-NOT-FOUND))))

;; Archive an existing highlight so that it no longer counts as "active".
(define-public (archive-highlight (highlight-id uint))
  (let ((maybe-h (map-get? highlights { id: highlight-id })))
    (match maybe-h
      highlight
        (let ((owner (get owner highlight)))
          (if (is-eq owner tx-sender)
              (let ((book-id (get book-id highlight)))
                (begin
                  (map-set highlights
                    { id: highlight-id }
                    { book-id:       book-id
                      owner:         owner
                      text:          (get text highlight)
                      insight-score: (get insight-score highlight)
                      archived:      true })
                  (update-stats-on-archive book-id owner)
                  (ok true)))
              (err ERR-UNAUTHORIZED)))
      none (err ERR-HIGHLIGHT-NOT-FOUND))))

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;; read-only functions
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;

;; Fetch a highlight by id. Caller is not restricted; this is view-only.
(define-read-only (get-highlight (highlight-id uint))
  (map-get? highlights { id: highlight-id }))

;; Fetch aggregated stats for a (book-id, owner) pair.
;; Returns an optional with fields:
;; - total-score
;; - active-count
;; - archived-count
(define-read-only (get-book-insight-stats
    (book-id uint)
    (owner principal))
  (map-get? book-insight-stats { book-id: book-id, owner: owner }))

;; Convenience: get stats for the caller.
(define-read-only (get-my-book-insight-stats (book-id uint))
  (get-book-insight-stats book-id tx-sender))
