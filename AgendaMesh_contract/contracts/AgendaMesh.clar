;; title: AgendaMesh
;; version: 1.0.0
;; summary: Collaborative conference programming through session-ranking and workshop-prioritization governance
;; description: AgendaMesh enables conference organizers and attendees to propose sessions/workshops,
;;   vote to rank them, and govern which sessions are prioritized on the agenda.

;; ---------------------------------------------------------------
;; Constants
;; ---------------------------------------------------------------

;; Contract deployer is the initial admin
(define-constant CONTRACT_OWNER tx-sender)

;; Error codes
(define-constant ERR_NOT_AUTHORIZED (err u100))
(define-constant ERR_ALREADY_EXISTS (err u101))
(define-constant ERR_NOT_FOUND (err u102))
(define-constant ERR_ALREADY_VOTED (err u103))
(define-constant ERR_CONFERENCE_NOT_ACTIVE (err u104))
(define-constant ERR_SESSION_NOT_ACTIVE (err u105))
(define-constant ERR_INVALID_INPUT (err u106))
(define-constant ERR_VOTING_CLOSED (err u107))
(define-constant ERR_VOTING_OPEN (err u108))
(define-constant ERR_MAX_REACHED (err u109))

;; Session types
(define-constant SESSION_TYPE_TALK u1)
(define-constant SESSION_TYPE_WORKSHOP u2)
(define-constant SESSION_TYPE_PANEL u3)

;; Status values
(define-constant STATUS_ACTIVE u1)
(define-constant STATUS_CLOSED u2)
(define-constant STATUS_FINALIZED u3)

;; Limits
(define-constant MAX_SESSIONS_PER_CONFERENCE u50)
(define-constant MAX_VOTE_WEIGHT u10)

;; ---------------------------------------------------------------
;; Data Variables
;; ---------------------------------------------------------------

(define-data-var conference-id-nonce uint u0)
(define-data-var session-id-nonce uint u0)

;; ---------------------------------------------------------------
;; Data Maps
;; ---------------------------------------------------------------

;; Tracks admin privileges
(define-map admins principal bool)

;; Conference registry
(define-map conferences uint {
  name: (string-ascii 80),
  organizer: principal,
  status: uint,
  session-count: uint,
  voting-open: bool,
  created-at: uint
})

;; Session / workshop proposals
(define-map sessions uint {
  conference-id: uint,
  proposer: principal,
  title: (string-ascii 120),
  session-type: uint,
  description: (string-ascii 256),
  vote-count: uint,
  weighted-score: uint,
  status: uint,
  created-at: uint
})

;; Maps session-id -> rank (set after finalization)
(define-map session-rank uint uint)

;; Track which sessions belong to a conference (conference-id, index) -> session-id
(define-map conference-sessions { conference-id: uint, index: uint } uint)

;; Track voter participation: (session-id, voter) -> weight
(define-map votes { session-id: uint, voter: principal } uint)

;; Delegate voting power to another principal for a conference
(define-map delegates { conference-id: uint, delegator: principal } principal)

;; ---------------------------------------------------------------
;; Private Functions
;; ---------------------------------------------------------------

(define-private (is-admin (who principal))
  (or (is-eq who CONTRACT_OWNER)
      (default-to false (map-get? admins who)))
)

(define-private (is-organizer (conf-id uint) (who principal))
  (match (map-get? conferences conf-id)
    conf (is-eq (get organizer conf) who)
    false
  )
)

(define-private (is-admin-or-organizer (conf-id uint) (who principal))
  (or (is-admin who) (is-organizer conf-id who))
)

;; ---------------------------------------------------------------
;; Public Functions - Admin Management
;; ---------------------------------------------------------------

(define-public (add-admin (new-admin principal))
  (begin
    (asserts! (is-admin tx-sender) ERR_NOT_AUTHORIZED)
    (ok (map-set admins new-admin true))
  )
)

(define-public (remove-admin (target principal))
  (begin
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_NOT_AUTHORIZED)
    (ok (map-delete admins target))
  )
)

;; ---------------------------------------------------------------
;; Public Functions - Conference Management
;; ---------------------------------------------------------------

(define-public (create-conference (name (string-ascii 80)))
  (let (
    (new-id (+ (var-get conference-id-nonce) u1))
  )
    (asserts! (> (len name) u0) ERR_INVALID_INPUT)
    (map-set conferences new-id {
      name: name,
      organizer: tx-sender,
      status: STATUS_ACTIVE,
      session-count: u0,
      voting-open: false,
      created-at: stacks-block-height
    })
    (var-set conference-id-nonce new-id)
    (ok new-id)
  )
)

(define-public (open-voting (conf-id uint))
  (let (
    (conf (unwrap! (map-get? conferences conf-id) ERR_NOT_FOUND))
  )
    (asserts! (is-admin-or-organizer conf-id tx-sender) ERR_NOT_AUTHORIZED)
    (asserts! (is-eq (get status conf) STATUS_ACTIVE) ERR_CONFERENCE_NOT_ACTIVE)
    (asserts! (not (get voting-open conf)) ERR_VOTING_OPEN)
    (map-set conferences conf-id (merge conf { voting-open: true }))
    (ok true)
  )
)

(define-public (close-voting (conf-id uint))
  (let (
    (conf (unwrap! (map-get? conferences conf-id) ERR_NOT_FOUND))
  )
    (asserts! (is-admin-or-organizer conf-id tx-sender) ERR_NOT_AUTHORIZED)
    (asserts! (get voting-open conf) ERR_VOTING_CLOSED)
    (map-set conferences conf-id (merge conf { voting-open: false }))
    (ok true)
  )
)

(define-public (close-conference (conf-id uint))
  (let (
    (conf (unwrap! (map-get? conferences conf-id) ERR_NOT_FOUND))
  )
    (asserts! (is-admin-or-organizer conf-id tx-sender) ERR_NOT_AUTHORIZED)
    (asserts! (is-eq (get status conf) STATUS_ACTIVE) ERR_CONFERENCE_NOT_ACTIVE)
    (map-set conferences conf-id (merge conf { status: STATUS_CLOSED, voting-open: false }))
    (ok true)
  )
)

;; ---------------------------------------------------------------
;; Public Functions - Session / Workshop Proposals
;; ---------------------------------------------------------------

(define-public (propose-session
    (conf-id uint)
    (title (string-ascii 120))
    (session-type uint)
    (description (string-ascii 256))
  )
  (let (
    (conf (unwrap! (map-get? conferences conf-id) ERR_NOT_FOUND))
    (new-id (+ (var-get session-id-nonce) u1))
    (current-count (get session-count conf))
  )
    (asserts! (is-eq (get status conf) STATUS_ACTIVE) ERR_CONFERENCE_NOT_ACTIVE)
    (asserts! (> (len title) u0) ERR_INVALID_INPUT)
    (asserts! (or (is-eq session-type SESSION_TYPE_TALK)
                  (is-eq session-type SESSION_TYPE_WORKSHOP)
                  (is-eq session-type SESSION_TYPE_PANEL))
              ERR_INVALID_INPUT)
    (asserts! (< current-count MAX_SESSIONS_PER_CONFERENCE) ERR_MAX_REACHED)

    (map-set sessions new-id {
      conference-id: conf-id,
      proposer: tx-sender,
      title: title,
      session-type: session-type,
      description: description,
      vote-count: u0,
      weighted-score: u0,
      status: STATUS_ACTIVE,
      created-at: stacks-block-height
    })
    (map-set conference-sessions { conference-id: conf-id, index: current-count } new-id)
    (map-set conferences conf-id (merge conf { session-count: (+ current-count u1) }))
    (var-set session-id-nonce new-id)
    (ok new-id)
  )
)

(define-public (cancel-session (session-id uint))
  (let (
    (session (unwrap! (map-get? sessions session-id) ERR_NOT_FOUND))
  )
    (asserts! (or (is-eq tx-sender (get proposer session))
                  (is-admin-or-organizer (get conference-id session) tx-sender))
              ERR_NOT_AUTHORIZED)
    (map-set sessions session-id (merge session { status: STATUS_CLOSED }))
    (ok true)
  )
)

;; ---------------------------------------------------------------
;; Public Functions - Voting & Ranking
;; ---------------------------------------------------------------

(define-public (vote-for-session (session-id uint) (weight uint))
  (let (
    (session (unwrap! (map-get? sessions session-id) ERR_NOT_FOUND))
    (conf (unwrap! (map-get? conferences (get conference-id session)) ERR_NOT_FOUND))
    (effective-voter (default-to tx-sender
      (map-get? delegates { conference-id: (get conference-id session), delegator: tx-sender })))
  )
    ;; Validate state
    (asserts! (get voting-open conf) ERR_VOTING_CLOSED)
    (asserts! (is-eq (get status session) STATUS_ACTIVE) ERR_SESSION_NOT_ACTIVE)
    (asserts! (and (>= weight u1) (<= weight MAX_VOTE_WEIGHT)) ERR_INVALID_INPUT)
    ;; One vote per voter per session
    (asserts! (is-none (map-get? votes { session-id: session-id, voter: tx-sender })) ERR_ALREADY_VOTED)

    ;; Record vote
    (map-set votes { session-id: session-id, voter: tx-sender } weight)
    ;; Update tallies
    (map-set sessions session-id (merge session {
      vote-count: (+ (get vote-count session) u1),
      weighted-score: (+ (get weighted-score session) weight)
    }))
    (ok true)
  )
)

;; Delegate your vote to another principal for a specific conference
(define-public (delegate-vote (conf-id uint) (delegate-to principal))
  (begin
    (asserts! (is-some (map-get? conferences conf-id)) ERR_NOT_FOUND)
    (asserts! (not (is-eq tx-sender delegate-to)) ERR_INVALID_INPUT)
    (map-set delegates { conference-id: conf-id, delegator: tx-sender } delegate-to)
    (ok true)
  )
)

(define-public (revoke-delegation (conf-id uint))
  (begin
    (asserts! (is-some (map-get? conferences conf-id)) ERR_NOT_FOUND)
    (ok (map-delete delegates { conference-id: conf-id, delegator: tx-sender }))
  )
)

;; Organizer / admin assigns a final rank to a session after voting closes
(define-public (set-session-rank (session-id uint) (rank uint))
  (let (
    (session (unwrap! (map-get? sessions session-id) ERR_NOT_FOUND))
    (conf (unwrap! (map-get? conferences (get conference-id session)) ERR_NOT_FOUND))
  )
    (asserts! (is-admin-or-organizer (get conference-id session) tx-sender) ERR_NOT_AUTHORIZED)
    (asserts! (not (get voting-open conf)) ERR_VOTING_OPEN)
    (asserts! (> rank u0) ERR_INVALID_INPUT)
    (map-set session-rank session-id rank)
    (map-set sessions session-id (merge session { status: STATUS_FINALIZED }))
    (ok true)
  )
)

;; ---------------------------------------------------------------
;; Read-Only Functions
;; ---------------------------------------------------------------

(define-read-only (get-conference (conf-id uint))
  (map-get? conferences conf-id)
)

(define-read-only (get-session (session-id uint))
  (map-get? sessions session-id)
)

(define-read-only (get-session-rank (session-id uint))
  (map-get? session-rank session-id)
)

(define-read-only (get-vote (session-id uint) (voter principal))
  (map-get? votes { session-id: session-id, voter: voter })
)

(define-read-only (get-conference-session-id (conf-id uint) (index uint))
  (map-get? conference-sessions { conference-id: conf-id, index: index })
)

(define-read-only (get-delegate (conf-id uint) (delegator principal))
  (map-get? delegates { conference-id: conf-id, delegator: delegator })
)

(define-read-only (get-conference-count)
  (var-get conference-id-nonce)
)

(define-read-only (get-session-count)
  (var-get session-id-nonce)
)

(define-read-only (is-voting-open (conf-id uint))
  (match (map-get? conferences conf-id)
    conf (ok (get voting-open conf))
    ERR_NOT_FOUND
  )
)

(define-read-only (get-session-score (session-id uint))
  (match (map-get? sessions session-id)
    session (ok { vote-count: (get vote-count session), weighted-score: (get weighted-score session) })
    ERR_NOT_FOUND
  )
)
