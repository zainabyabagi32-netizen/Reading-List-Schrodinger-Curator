;; bookmark-teleportation-engine
;;
;; A contract that models how a reader's bookmark seems to "teleport"
;; forward through a book, independent of real reading progress.
;; Each bookmark is scoped to a (book-id, reader principal) pair.
;;
;; Design goals:
;; - No traits and no cross-contract calls.
;; - Introspectable movement history for reflection.

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;; constants
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;

(define-constant ERR-BOOKMARK-NOT-FOUND  u200)
(define-constant ERR-UNAUTHORIZED        u201)
(define-constant ERR-INVALID-TELEPORT    u202)

(define-constant MAX-MOVE-NOTE-BYTES u80)

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;; maps
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;

;; Current bookmark state per (book-id, owner).
(define-map bookmarks
  ((book-id uint) (owner principal))
  ((position uint)
   (max-position uint)
   (moves-count uint)
   (last-moved uint)))

;; History of discrete bookmark moves.
;; For each (book-id, owner) we maintain a monotonically increasing
;; `seq` number to preserve ordering.
(define-map bookmark-moves
  ((book-id uint) (owner principal) (seq uint))
  ((from-position uint)
   (to-position uint)
   (moved-at uint)
   (note (buff MAX-MOVE-NOTE-BYTES))))

;; Per (book-id, owner) sequence counters for move history.
(define-map move-counters
  ((book-id uint) (owner principal))
  ((next-seq uint)))

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;; helpers
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;

(define-read-only (err-bookmark-not-found)
  (err ERR-BOOKMARK-NOT-FOUND))

(define-read-only (err-unauthorized-bookmark)
  (err ERR-UNAUTHORIZED))

(define-read-only (err-invalid-teleport)
  (err ERR-INVALID-TELEPORT))

;; Internal: fetch the current bookmark for (book-id, owner).
(define-private (get-bookmark-or-err (book-id uint) (owner principal))
  (let ((maybe (map-get? bookmarks { book-id: book-id, owner: owner })))
    (match maybe
      bookmark bookmark
      none     (unwrap-panic (err-bookmark-not-found)))))

;; Internal: get and increment the next sequence id for a (book-id, owner).
(define-private (next-move-seq (book-id uint) (owner principal))
  (let ((maybe (map-get? move-counters { book-id: book-id, owner: owner })))
    (match maybe
      counter
        (let ((current (get next-seq counter)))
          (begin
            (map-set move-counters
              { book-id: book-id, owner: owner }
              { next-seq: (+ current u1) })
            current))
      none
        (begin
          (map-insert move-counters
            { book-id: book-id, owner: owner }
            { next-seq: u2 })
          u1))))

;; Internal: record a single movement event.
(define-private (record-move
    (book-id uint)
    (owner principal)
    (from uint)
    (to uint)
    (note (buff MAX-MOVE-NOTE-BYTES)))
  (let ((seq (next-move-seq book-id owner)))
    (map-insert bookmark-moves
      { book-id: book-id, owner: owner, seq: seq }
      { from-position: from
        to-position:   to
        moved-at:      (block-height)
        note:          note }))
  true)

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;; public functions
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;

;; Initialize a bookmark for a given book.
;; - `position` and `max-position` are logical units (e.g. pages).
;; - Fails if a bookmark already exists for this (book-id, sender).
(define-public (init-bookmark
    (book-id uint)
    (position uint)
    (max-position uint))
  (let ((owner tx-sender))
    (let ((existing (map-get? bookmarks { book-id: book-id, owner: owner })))
      (match existing
        some-bookmark (err ERR-INVALID-TELEPORT) ;; cannot re-initialize
        none
          (begin
            (map-insert bookmarks
              { book-id: book-id, owner: owner }
              { position:     position
                max-position: max-position
                moves-count:  u0
                last-moved:   (block-height) })
            (ok true))))))

;; Teleport the bookmark to a new absolute position.
;; Rules:
;; - New position must be >= current position.
;; - New position must be <= max-position.
;; - Caller must own the bookmark.
(define-public (teleport-bookmark
    (book-id uint)
    (new-position uint)
    (note (buff MAX-MOVE-NOTE-BYTES)))
  (let ((owner tx-sender))
    (let ((bookmark (get-bookmark-or-err book-id owner)))
      (let ((current (get position bookmark))
            (max-pos (get max-position bookmark)))
        (if (or (< new-position current) (> new-position max-pos))
            (err ERR-INVALID-TELEPORT)
            (let ((moves (get moves-count bookmark)))
              (begin
                (map-set bookmarks
                  { book-id: book-id, owner: owner }
                  { position:     new-position
                    max-position: max-pos
                    moves-count:  (+ moves u1)
                    last-moved:   (block-height) })
                (record-move book-id owner current new-position note)
                (ok true))))))))

;; Convenience: move the bookmark forward by a delta.
(define-public (nudge-bookmark-forward
    (book-id uint)
    (delta uint)
    (note (buff MAX-MOVE-NOTE-BYTES)))
  (let ((owner tx-sender))
    (let ((bookmark (get-bookmark-or-err book-id owner)))
      (let ((current (get position bookmark))
            (max-pos (get max-position bookmark)))
        (let ((target (+ current delta)))
          (if (> target max-pos)
              (err ERR-INVALID-TELEPORT)
              (teleport-bookmark book-id target note)))))))

;; Reset the bookmark back to the beginning (position u0).
(define-public (reset-bookmark (book-id uint))
  (let ((owner tx-sender))
    (let ((bookmark (get-bookmark-or-err book-id owner)))
      (let ((max-pos (get max-position bookmark)))
        (begin
          (map-set bookmarks
            { book-id: book-id, owner: owner }
            { position:     u0
              max-position: max-pos
              moves-count:  (+ (get moves-count bookmark) u1)
              last-moved:   (block-height) })
          (record-move book-id owner (get position bookmark) u0 0x)
          (ok true))))))

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;; read-only functions
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;

;; Get the current bookmark for a (book-id, owner).
(define-read-only (get-bookmark
    (book-id uint)
    (owner principal))
  (map-get? bookmarks { book-id: book-id, owner: owner }))

;; Convenience: get the caller's bookmark for a book.
(define-read-only (get-my-bookmark (book-id uint))
  (get-bookmark book-id tx-sender))

;; Read the last recorded move for a (book-id, owner), if any.
(define-read-only (get-last-move
    (book-id uint)
    (owner principal))
  (let ((maybe-counter (map-get? move-counters { book-id: book-id, owner: owner })))
    (match maybe-counter
      counter
        (let ((next (get next-seq counter)))
          (if (<= next u1)
              none
              (let ((last-seq (- next u1)))
                (map-get? bookmark-moves
                  { book-id: book-id, owner: owner, seq: last-seq }))))
      none none)))

;; Convenience: read the caller's last move.
(define-read-only (get-my-last-move (book-id uint))
  (get-last-move book-id tx-sender))
