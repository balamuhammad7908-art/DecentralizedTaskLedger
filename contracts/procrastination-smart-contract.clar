;; procrastination-smart-contract
;; Automatically mint NFTs of unfinished tasks for perpetual shame

;; constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-already-completed (err u102))
(define-constant err-invalid-priority (err u103))
(define-constant err-task-expired (err u104))
(define-constant err-insufficient-balance (err u105))

;; NFT definition for shame tokens
(define-non-fungible-token procrastination-nft uint)

;; Fungible token for shame points
(define-fungible-token shame-token u1000000000)

;; data maps and vars
(define-data-var task-counter uint u0)
(define-data-var nft-counter uint u0)
(define-data-var total-shame-minted uint u0)

;; Task data structure
(define-map tasks
  { task-id: uint }
  {
    creator: principal,
    task-name: (string-ascii 256),
    description: (string-ascii 512),
    priority: uint,
    deadline: uint,
    created-at: uint,
    completed: bool,
    shame-score: uint,
    nft-minted: bool
  }
)

;; User shame statistics
(define-map user-stats
  { user: principal }
  {
    total-tasks: uint,
    completed-tasks: uint,
    shame-score: uint,
    nft-count: uint,
    last-activity: uint
  }
)

;; Task categories for better organization
(define-map task-categories
  { category-id: uint }
  {
    name: (string-ascii 64),
    description: (string-ascii 256),
    shame-multiplier: uint
  }
)

;; Achievement system
(define-map achievements
  { achievement-id: uint }
  {
    name: (string-ascii 128),
    description: (string-ascii 256),
    requirement: uint,
    reward: uint
  }
)

;; User achievements tracking
(define-map user-achievements
  { user: principal, achievement-id: uint }
  { earned-at: uint }
)

;; private functions

;; Calculate shame score based on task priority and delay
(define-private (calculate-shame-score (priority uint) (delay uint))
  (let (
    (base-shame (* priority u10))
    (delay-multiplier (/ delay u86400)) ;; days late
  )
    (+ base-shame (* delay-multiplier u5))
  )
)

;; Update user statistics
(define-private (update-user-stats (user principal) (shame-increment uint) (task-increment uint) (completion bool))
  (let (
    (current-stats (default-to 
      { total-tasks: u0, completed-tasks: u0, shame-score: u0, nft-count: u0, last-activity: u0 }
      (map-get? user-stats { user: user })
    ))
  )
    (map-set user-stats
      { user: user }
      {
        total-tasks: (+ (get total-tasks current-stats) task-increment),
        completed-tasks: (if completion 
          (+ (get completed-tasks current-stats) u1)
          (get completed-tasks current-stats)
        ),
        shame-score: (+ (get shame-score current-stats) shame-increment),
        nft-count: (get nft-count current-stats),
        last-activity: stacks-block-height
      }
    )
  )
)

;; Check if user qualifies for achievements
(define-private (check-achievements (user principal))
  (let (
    (user-shame (get-shame-score user))
  )
    ;; Achievement 1: First shame NFT
    (if (and (>= user-shame u10) (is-none (map-get? user-achievements { user: user, achievement-id: u1 })))
      (map-set user-achievements { user: user, achievement-id: u1 } { earned-at: stacks-block-height })
      true
    )
    ;; Achievement 2: Procrastination master (100+ shame points)
    (if (and (>= user-shame u100) (is-none (map-get? user-achievements { user: user, achievement-id: u2 })))
      (map-set user-achievements { user: user, achievement-id: u2 } { earned-at: stacks-block-height })
      true
    )
  )
)

;; public functions

;; Create a new task
(define-public (create-task (task-name (string-ascii 256)) (description (string-ascii 512)) (priority uint) (deadline uint))
  (let (
    (task-id (+ (var-get task-counter) u1))
  )
    (asserts! (and (>= priority u1) (<= priority u5)) err-invalid-priority)
    (asserts! (> deadline stacks-block-height) err-task-expired)
    
    (map-set tasks
      { task-id: task-id }
      {
        creator: tx-sender,
        task-name: task-name,
        description: description,
        priority: priority,
        deadline: deadline,
        created-at: stacks-block-height,
        completed: false,
        shame-score: u0,
        nft-minted: false
      }
    )
    
    (var-set task-counter task-id)
    (update-user-stats tx-sender u0 u1 false)
    (ok task-id)
  )
)

;; Mark task as incomplete and mint shame NFT
(define-public (mark-task-incomplete (task-id uint))
  (let (
    (task (unwrap! (map-get? tasks { task-id: task-id }) err-not-found))
    (current-time stacks-block-height)
    (delay (if (> current-time (get deadline task)) (- current-time (get deadline task)) u0))
    (shame-score (calculate-shame-score (get priority task) delay))
    (nft-id (+ (var-get nft-counter) u1))
  )
    (asserts! (is-eq tx-sender (get creator task)) err-owner-only)
    (asserts! (not (get completed task)) err-already-completed)
    (asserts! (not (get nft-minted task)) err-already-completed)
    
    ;; Mint shame NFT
    (try! (nft-mint? procrastination-nft nft-id tx-sender))
    
    ;; Mint shame tokens
    (try! (ft-mint? shame-token shame-score tx-sender))
    
    ;; Update task
    (map-set tasks
      { task-id: task-id }
      (merge task {
        shame-score: shame-score,
        nft-minted: true
      })
    )
    
    ;; Update counters
    (var-set nft-counter nft-id)
    (var-set total-shame-minted (+ (var-get total-shame-minted) shame-score))
    
    ;; Update user stats
    (update-user-stats tx-sender shame-score u0 false)
    
    ;; Check achievements
    (check-achievements tx-sender)
    
    (ok nft-id)
  )
)

;; Complete a task (reduces shame)
(define-public (complete-task (task-id uint))
  (let (
    (task (unwrap! (map-get? tasks { task-id: task-id }) err-not-found))
  )
    (asserts! (is-eq tx-sender (get creator task)) err-owner-only)
    (asserts! (not (get completed task)) err-already-completed)
    
    (map-set tasks
      { task-id: task-id }
      (merge task { completed: true })
    )
    
    (update-user-stats tx-sender u0 u0 true)
    (ok true)
  )
)

;; Burn shame tokens to reduce shame score (redemption mechanism)
(define-public (burn-shame-tokens (amount uint))
  (begin
    (try! (ft-burn? shame-token amount tx-sender))
    (let (
      (current-stats (default-to 
        { total-tasks: u0, completed-tasks: u0, shame-score: u0, nft-count: u0, last-activity: u0 }
        (map-get? user-stats { user: tx-sender })
      ))
      (new-shame-score (if (> (get shame-score current-stats) amount)
        (- (get shame-score current-stats) amount)
        u0
      ))
    )
      (map-set user-stats
        { user: tx-sender }
        (merge current-stats { shame-score: new-shame-score })
      )
      (ok new-shame-score)
    )
  )
)

;; read-only functions

;; Get task details
(define-read-only (get-task-details (task-id uint))
  (map-get? tasks { task-id: task-id })
)

;; Get user shame score
(define-read-only (get-shame-score (user principal))
  (get shame-score (default-to 
    { total-tasks: u0, completed-tasks: u0, shame-score: u0, nft-count: u0, last-activity: u0 }
    (map-get? user-stats { user: user })
  ))
)

;; Get user statistics
(define-read-only (get-user-stats (user principal))
  (map-get? user-stats { user: user })
)

;; Get total tasks created
(define-read-only (get-total-tasks)
  (var-get task-counter)
)

;; Get total NFTs minted
(define-read-only (get-total-nfts)
  (var-get nft-counter)
)

;; Get total shame minted
(define-read-only (get-total-shame-minted)
  (var-get total-shame-minted)
)

;; Check if user has achievement
(define-read-only (has-achievement (user principal) (achievement-id uint))
  (is-some (map-get? user-achievements { user: user, achievement-id: achievement-id }))
)

;; Get NFT owner
(define-read-only (get-nft-owner (nft-id uint))
  (nft-get-owner? procrastination-nft nft-id)
)

;; Get shame token balance
(define-read-only (get-shame-balance (user principal))
  (ft-get-balance shame-token user)
)
