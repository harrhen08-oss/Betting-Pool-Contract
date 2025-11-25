;; Betting Pool Contract - Prediction markets need trustless pool management
;;
;; This contract manages a single prediction-market style betting pool.
;; Liquidity providers deposit STX into a shared pool and receive pool shares.
;; Bettors place YES/NO bets. After resolution, winnings are paid out from the pool
;; and LPs can withdraw their proportional remaining share.

(define-constant ERR-NOT-OWNER u100)
(define-constant ERR-MARKET-ALREADY-CREATED u101)
(define-constant ERR-MARKET-NOT-CREATED u102)
(define-constant ERR-MARKET-ALREADY-RESOLVED u103)
(define-constant ERR-MARKET-NOT-RESOLVED u104)
(define-constant ERR-BETTING-CLOSED u105)
(define-constant ERR-INVALID-AMOUNT u106)
(define-constant ERR-NO-SHARES u107)
(define-constant ERR-INSUFFICIENT-SHARES u108)
(define-constant ERR-NO-POSITION u109)
(define-constant ERR-ALREADY-CLAIMED u110)

(define-data-var contract-owner principal tx-sender)

;; There is a single market for simplicity, identified implicitly by this contract.
(define-data-var market-created bool false)
(define-data-var market-question (string-utf8 256) "")
(define-data-var market-resolve-height uint u0)
(define-data-var market-resolved bool false)
(define-data-var winning-outcome bool false) ;; true = YES, false = NO

;; Liquidity tracking
(define-data-var total-shares uint u0)
(define-data-var pool-balance uint u0) ;; STX held by the contract backing the pool

(define-map lp-shares
  { lp: principal }
  { shares: uint })

;; Betting positions: each address has a YES and NO stake.
(define-map bets
  { bettor: principal }
  { yes-stake: uint, no-stake: uint, claimed: bool })

;; Helper: only owner
(define-read-only (is-owner (who principal))
  (is-eq who (var-get contract-owner)))

(define-public (set-owner (new-owner principal))
  (begin
    (asserts! (is-owner tx-sender) (err ERR-NOT-OWNER))
    (var-set contract-owner new-owner)
    (ok new-owner)))

;; Create a new market with a question and a block height after which betting is closed.
(define-public (create-market (question (string-utf8 256)) (resolve-height uint))
  (begin
    (asserts! (is-owner tx-sender) (err ERR-NOT-OWNER))
    (asserts! (not (var-get market-created)) (err ERR-MARKET-ALREADY-CREATED))
    (var-set market-created true)
    (var-set market-question question)
    (var-set market-resolve-height resolve-height)
    (ok true)))

;; Liquidity: deposit STX into the pool and mint proportional shares.
;; First LP mints 1:1 shares to STX. Later LPs mint based on pool ratio.
(define-public (provide-liquidity (amount uint))
  (begin
    (asserts! (var-get market-created) (err ERR-MARKET-NOT-CREATED))
    (asserts! (> amount u0) (err ERR-INVALID-AMOUNT))
    (asserts! (not (var-get market-resolved)) (err ERR-MARKET-ALREADY-RESOLVED))

    (try! (stx-transfer? amount tx-sender current-contract))

    (let
      (
        (current-pool (var-get pool-balance))
        (current-shares (var-get total-shares))
        (minted-shares (if (is-eq current-shares u0)
                           amount
                           (/ (* amount current-shares) current-pool)))
      )
      (asserts! (> minted-shares u0) (err ERR-INVALID-AMOUNT))

      (var-set pool-balance (+ current-pool amount))
      (var-set total-shares (+ current-shares minted-shares))

      (let
        (
          (lp (default-to { shares: u0 }
                           (map-get? lp-shares { lp: tx-sender })))
          (new-shares (+ (get shares lp) minted-shares))
        )
        (map-set lp-shares { lp: tx-sender } { shares: new-shares })
        (ok minted-shares))))

;; Withdraw liquidity by burning pool shares and receiving a proportional
;; amount of STX from the pool.
(define-public (withdraw-liquidity (shares-to-burn uint))
  (let
    (
      (lp-record (map-get? lp-shares { lp: tx-sender }))
    )
    (match lp-record lp
      (begin
        (asserts! (> shares-to-burn u0) (err ERR-INVALID-AMOUNT))
        (let
          (
            (current-shares (get shares lp))
          )
          (asserts! (> current-shares u0) (err ERR-NO-SHARES))
          (asserts! (<= shares-to-burn current-shares) (err ERR-INSUFFICIENT-SHARES))
          (let
            (
              (total-shares (var-get total-shares))
              (pool (var-get pool-balance))
              (amount (/ (* shares-to-burn pool) total-shares))
            )
            (asserts! (> amount u0) (err ERR-INVALID-AMOUNT))
            (var-set total-shares (- total-shares shares-to-burn))
            (var-set pool-balance (- pool amount))
            (map-set lp-shares { lp: tx-sender } { shares: (- current-shares shares-to-burn) })
            (try! (stx-transfer? amount current-contract tx-sender))
            (ok amount))))
      (err ERR-NO-SHARES)))

;; Bettors place a YES or NO bet using STX.
(define-public (place-bet (bet-yes bool) (amount uint))
  (begin
    (asserts! (var-get market-created) (err ERR-MARKET-NOT-CREATED))
    (asserts! (not (var-get market-resolved)) (err ERR-MARKET-ALREADY-RESOLVED))
    (asserts! (<= block-height (var-get market-resolve-height)) (err ERR-BETTING-CLOSED))
    (asserts! (> amount u0) (err ERR-INVALID-AMOUNT))

    (try! (stx-transfer? amount tx-sender current-contract))

    (let
      (
        (existing (default-to { yes-stake: u0, no-stake: u0, claimed: false }
                               (map-get? bets { bettor: tx-sender })))
        (new-yes (if bet-yes (+ (get yes-stake existing) amount)
                          (get yes-stake existing)))
        (new-no (if bet-yes (get no-stake existing)
                         (+ (get no-stake existing) amount)))
      )
      (var-set pool-balance (+ (var-get pool-balance) amount))
      (map-set bets { bettor: tx-sender }
               { yes-stake: new-yes, no-stake: new-no, claimed: false })
      (ok { yes-stake: new-yes, no-stake: new-no }))))

;; Resolve the market to a winning outcome after the resolve height has passed.
;; For simplicity, the owner chooses the outcome. In a production setup, this
;; could be driven by an oracle or on-chain governance.
(define-public (resolve-market (outcome-yes bool))
  (begin
    (asserts! (is-owner tx-sender) (err ERR-NOT-OWNER))
    (asserts! (var-get market-created) (err ERR-MARKET-NOT-CREATED))
    (asserts! (not (var-get market-resolved)) (err ERR-MARKET-ALREADY-RESOLVED))
    (asserts! (> block-height (var-get market-resolve-height)) (err ERR-BETTING-CLOSED))

    (var-set market-resolved true)
    (var-set winning-outcome outcome-yes)
    (ok outcome-yes)))

;; Claim winnings after resolution. Winnings are paid proportionally from the
;; pool based on the bettor's stake on the winning side versus total winning stake.

(define-read-only (get-bet (who principal))
  (default-to { yes-stake: u0, no-stake: u0, claimed: false }
              (map-get? bets { bettor: who })))

(define-read-only (get-lp-shares (who principal))
  (default-to { shares: u0 }
              (map-get? lp-shares { lp: who })))

(define-private (total-winning-stake (outcome-yes bool))
  (fold bets
        (lambda (key value acc)
          (let
            (
              (yes (get yes-stake value))
              (no (get no-stake value))
            )
            (if outcome-yes
                (+ acc yes)
                (+ acc no))))
        u0))

(define-public (claim-winnings)
  (let
    (
      (record (map-get? bets { bettor: tx-sender }))
    )
    (match record r
      (let
        (
          (already-claimed (get claimed r))
        )
        (asserts! (not already-claimed) (err ERR-ALREADY-CLAIMED))
        (asserts! (var-get market-resolved) (err ERR-MARKET-NOT-RESOLVED))
        (let
          (
            (win-outcome (var-get winning-outcome))
            (user-stake (if win-outcome (get yes-stake r) (get no-stake r)))
          )
          (asserts! (> user-stake u0) (err ERR-NO-POSITION))
          (let
            (
              (total-win (total-winning-stake win-outcome))
              (pool (var-get pool-balance))
              (payout (/ (* user-stake pool) total-win))
            )
            (asserts! (> payout u0) (err ERR-INVALID-AMOUNT))
            ;; Mark as claimed and reduce pool balance
            (map-set bets { bettor: tx-sender }
                     { yes-stake: (get yes-stake r),
                       no-stake: (get no-stake r),
                       claimed: true })
            (var-set pool-balance (- pool payout))
            (try! (stx-transfer? payout current-contract tx-sender))
            (ok payout))))
      (err ERR-NO-POSITION)))

;; Simple views
(define-read-only (get-market)
  { created: (var-get market-created),
    question: (var-get market-question),
    resolve-height: (var-get market-resolve-height),
    resolved: (var-get market-resolved),
    winning-outcome: (var-get winning-outcome) })

(define-read-only (get-pool)
  { balance: (var-get pool-balance),
    total-shares: (var-get total-shares) })
