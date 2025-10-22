;; Decentralized Insurance Protocol Smart Contract
;; A smart contract enabling peer-to-peer insurance coverage where users can purchase protection,
;; file claims, and receive automated payouts from a shared insurance pool managed on-chain.
;; Enhanced with coverage upgrade functionality and pool contribution rewards system.

;; Error constants - validation and authorization failures
(define-constant ERR-INVALID-AMOUNT (err u100))
(define-constant ERR-INSUFFICIENT-POOL-BALANCE (err u101))
(define-constant ERR-CLAIM-DOES-NOT-EXIST (err u102))
(define-constant ERR-UNAUTHORIZED-ACCESS (err u103))
(define-constant ERR-COVERAGE-ALREADY-EXISTS (err u104))
(define-constant ERR-INVALID-PRINCIPAL-ADDRESS (err u105))
(define-constant ERR-NO-ACTIVE-COVERAGE (err u106))
(define-constant ERR-AMOUNT-CANNOT-BE-ZERO (err u107))
(define-constant ERR-CLAIM-ALREADY-FINALIZED (err u108))
(define-constant ERR-INSURANCE-POOL-DEPLETED (err u109))
(define-constant ERR-CLAIM-WINDOW-EXPIRED (err u110))
(define-constant ERR-CLAIM-EXCEEDS-COVERAGE (err u111))
(define-constant ERR-UPGRADE-AMOUNT-TOO-LOW (err u112))
(define-constant ERR-REWARDS-NOT-AVAILABLE (err u113))
(define-constant ERR-NO-CONTRIBUTIONS-FOUND (err u114))

;; Configuration constants
(define-constant claim-review-window u4320) ;; Blocks available for claim processing (approx 30 days at 10min/block)
(define-constant reward-calculation-rate u5) ;; 5% reward rate on pool contributions per reward period
(define-constant reward-eligibility-period u2160) ;; Blocks before rewards can be claimed (approx 15 days)

;; Contract state variables
(define-data-var total-pool-funds uint u0) ;; Aggregate STX held in insurance pool
(define-data-var protocol-administrator principal tx-sender) ;; Address authorized to manage claims
(define-data-var total-rewards-distributed uint u0) ;; Cumulative rewards paid to contributors

;; Data storage maps
(define-map active-coverage-policies principal uint) ;; Maps policyholder address to insured amount
(define-map submitted-claims 
  { policy-holder: principal, requested-amount: uint } 
  { claim-status: (string-ascii 20), submission-block: uint, disbursed-amount: uint })
(define-map pool-contributions 
  principal 
  { total-contributed: uint, contribution-block: uint, rewards-claimed: uint }) ;; Tracks contributions and rewards

;; Public function: Acquire insurance coverage by depositing STX into the pool
;; Parameters:
;;   - coverage-amount: The STX amount to insure (also the premium paid)
;; Returns: (ok true) on success, error code on failure
(define-public (acquire-coverage (coverage-amount uint))
  (let ((policy-buyer tx-sender))
    ;; Validate coverage amount is greater than zero
    (asserts! (> coverage-amount u0) ERR-AMOUNT-CANNOT-BE-ZERO)
    ;; Ensure buyer doesn't already have active coverage
    (asserts! (is-none (map-get? active-coverage-policies policy-buyer)) ERR-COVERAGE-ALREADY-EXISTS)
    ;; Transfer STX from buyer to contract
    (match (stx-transfer? coverage-amount policy-buyer (as-contract tx-sender))
      transfer-success (begin
        ;; Increase total pool funds
        (var-set total-pool-funds (+ (var-get total-pool-funds) coverage-amount))
        ;; Record the new coverage policy
        (map-set active-coverage-policies policy-buyer coverage-amount)
        ;; Track contribution for rewards eligibility
        (map-set pool-contributions policy-buyer {
          total-contributed: coverage-amount,
          contribution-block: block-height,
          rewards-claimed: u0
        })
        ;; Emit event for tracking
        (print { 
          event: "coverage-purchased", 
          insured-value: coverage-amount, 
          purchaser: policy-buyer 
        })
        (ok true))
      transfer-error (err transfer-error))))

;; Public function: Upgrade existing coverage by adding more funds
;; Parameters:
;;   - additional-coverage: STX amount to add to existing coverage
;; Returns: (ok new-total-coverage) on success, error code on failure
;; Allows policyholders to increase their coverage without canceling existing policy
(define-public (upgrade-coverage (additional-coverage uint))
  (let (
    (policy-holder tx-sender)
    (current-coverage (unwrap! (map-get? active-coverage-policies policy-holder) ERR-NO-ACTIVE-COVERAGE))
    (contribution-record (default-to 
      { total-contributed: u0, contribution-block: block-height, rewards-claimed: u0 }
      (map-get? pool-contributions policy-holder)))
  )
    ;; Validate upgrade amount is positive
    (asserts! (> additional-coverage u0) ERR-AMOUNT-CANNOT-BE-ZERO)
    ;; Ensure upgrade is meaningful (at least 10% of current coverage)
    (asserts! (>= additional-coverage (/ current-coverage u10)) ERR-UPGRADE-AMOUNT-TOO-LOW)
    ;; Transfer additional STX from buyer to contract
    (match (stx-transfer? additional-coverage policy-holder (as-contract tx-sender))
      transfer-success (begin
        (let ((new-coverage-total (+ current-coverage additional-coverage)))
          ;; Increase total pool funds
          (var-set total-pool-funds (+ (var-get total-pool-funds) additional-coverage))
          ;; Update coverage policy with new total
          (map-set active-coverage-policies policy-holder new-coverage-total)
          ;; Update contribution record for rewards tracking
          (map-set pool-contributions policy-holder {
            total-contributed: (+ (get total-contributed contribution-record) additional-coverage),
            contribution-block: (get contribution-block contribution-record),
            rewards-claimed: (get rewards-claimed contribution-record)
          })
          ;; Log upgrade event
          (print {
            event: "coverage-upgraded",
            policy-holder: policy-holder,
            additional-amount: additional-coverage,
            new-total-coverage: new-coverage-total
          })
          (ok new-coverage-total)))
      transfer-error (err transfer-error))))

;; Public function: Claim rewards based on pool contributions
;; Returns: (ok reward-amount) on success, error code on failure
;; Contributors earn rewards for keeping funds in the pool, incentivizing liquidity
(define-public (claim-contribution-rewards)
  (let (
    (contributor tx-sender)
    (contribution-data (unwrap! (map-get? pool-contributions contributor) ERR-NO-CONTRIBUTIONS-FOUND))
    (blocks-since-contribution (- block-height (get contribution-block contribution-data)))
    (eligible-contribution (get total-contributed contribution-data))
  )
    ;; Verify contributor has active coverage
    (asserts! (is-some (map-get? active-coverage-policies contributor)) ERR-NO-ACTIVE-COVERAGE)
    ;; Ensure minimum time has passed for reward eligibility
    (asserts! (>= blocks-since-contribution reward-eligibility-period) ERR-REWARDS-NOT-AVAILABLE)
    ;; Calculate reward amount based on contribution and time in pool
    (let (
      (reward-periods (/ blocks-since-contribution reward-eligibility-period))
      (reward-amount (/ (* eligible-contribution reward-calculation-rate reward-periods) u100))
      (pool-balance (var-get total-pool-funds))
    )
      ;; Ensure pool has sufficient funds for reward payout
      (asserts! (> pool-balance reward-amount) ERR-INSURANCE-POOL-DEPLETED)
      ;; Transfer reward from contract to contributor
      (match (as-contract (stx-transfer? reward-amount tx-sender contributor))
        reward-success (begin
          ;; Update pool balance
          (var-set total-pool-funds (- pool-balance reward-amount))
          ;; Track total rewards distributed
          (var-set total-rewards-distributed (+ (var-get total-rewards-distributed) reward-amount))
          ;; Update contributor's rewards record
          (map-set pool-contributions contributor {
            total-contributed: (get total-contributed contribution-data),
            contribution-block: block-height,
            rewards-claimed: (+ (get rewards-claimed contribution-data) reward-amount)
          })
          ;; Log reward claim event
          (print {
            event: "rewards-claimed",
            contributor: contributor,
            reward-amount: reward-amount,
            total-rewards-earned: (+ (get rewards-claimed contribution-data) reward-amount)
          })
          (ok reward-amount))
        reward-error (err reward-error)))))

;; Public function: Submit a claim against active insurance coverage
;; Parameters:
;;   - requested-payout: STX amount being claimed
;; Returns: (ok true) on successful submission, error code on failure
(define-public (submit-claim (requested-payout uint))
  (let (
    (claimant tx-sender)
    (coverage-limit (default-to u0 (map-get? active-coverage-policies claimant)))
  )
    ;; Validate claim amount is positive
    (asserts! (> requested-payout u0) ERR-AMOUNT-CANNOT-BE-ZERO)
    ;; Verify claimant has active coverage
    (asserts! (is-some (map-get? active-coverage-policies claimant)) ERR-NO-ACTIVE-COVERAGE)
    ;; Ensure claim doesn't exceed coverage limit
    (asserts! (>= coverage-limit requested-payout) ERR-INSUFFICIENT-POOL-BALANCE)
    ;; Prevent duplicate claims with same parameters
    (asserts! (is-none (map-get? submitted-claims { policy-holder: claimant, requested-amount: requested-payout })) ERR-CLAIM-ALREADY-FINALIZED)
    ;; Record the pending claim
    (map-set submitted-claims 
      { policy-holder: claimant, requested-amount: requested-payout } 
      { claim-status: "pending", submission-block: block-height, disbursed-amount: u0 })
    ;; Log claim submission
    (print { 
      event: "claim-submitted", 
      claimant: claimant, 
      payout-requested: requested-payout, 
      block-number: block-height 
    })
    (ok true)))

;; Private helper: Calculate actual payout based on pool liquidity
;; Parameters:
;;   - requested-payout: Amount claimant requested
;;   - available-liquidity: Current pool balance
;; Returns: The lesser of requested amount or available funds
(define-private (determine-payout-amount (requested-payout uint) (available-liquidity uint))
  (if (>= available-liquidity requested-payout)
      requested-payout
      available-liquidity))

;; Public function: Approve and disburse funds for a valid claim
;; Parameters:
;;   - policy-holder: Address of the claimant
;;   - requested-payout: Amount originally requested in claim
;; Returns: (ok payout-amount) on success, error code on failure
(define-public (authorize-claim-payout (policy-holder principal) (requested-payout uint))
  (let (
    (claim-identifier { policy-holder: policy-holder, requested-amount: requested-payout })
    (claim-details (unwrap! (map-get? submitted-claims claim-identifier) ERR-CLAIM-DOES-NOT-EXIST))
    (available-funds (var-get total-pool-funds))
    (coverage-limit (unwrap! (map-get? active-coverage-policies policy-holder) ERR-NO-ACTIVE-COVERAGE))
  )
    ;; Verify caller is protocol administrator
    (asserts! (is-eq tx-sender (var-get protocol-administrator)) ERR-UNAUTHORIZED-ACCESS)
    ;; Ensure claim is still in pending status
    (asserts! (is-eq (get claim-status claim-details) "pending") ERR-CLAIM-ALREADY-FINALIZED)
    ;; Check pool has funds available
    (asserts! (> available-funds u0) ERR-INSURANCE-POOL-DEPLETED)
    ;; Validate claim is within coverage limits
    (asserts! (<= requested-payout coverage-limit) ERR-CLAIM-EXCEEDS-COVERAGE)
    ;; Ensure claim is within review window
    (asserts! (< (- block-height (get submission-block claim-details)) claim-review-window) ERR-CLAIM-WINDOW-EXPIRED)
    ;; Calculate actual payout amount
    (let ((final-payout (determine-payout-amount requested-payout available-funds)))
      ;; Transfer STX from contract to claimant
      (match (as-contract (stx-transfer? final-payout tx-sender policy-holder))
        payout-success (begin
          ;; Reduce pool balance
          (var-set total-pool-funds (- available-funds final-payout))
          ;; Update claim status based on full or partial payment
          (if (< final-payout requested-payout)
              (map-set submitted-claims claim-identifier 
                { claim-status: "partially-paid", submission-block: block-height, disbursed-amount: final-payout })
              (begin
                ;; Full payout - remove claim and coverage records
                (map-delete submitted-claims claim-identifier)
                (map-delete active-coverage-policies policy-holder)))
          ;; Log payout event
          (print { 
            event: "claim-paid", 
            beneficiary: policy-holder, 
            original-request: requested-payout, 
            actual-payout: final-payout 
          })
          (ok final-payout))
        payout-error (err payout-error)))))

;; Public function: Deny a submitted claim
;; Parameters:
;;   - policy-holder: Address of the claimant
;;   - requested-payout: Amount in the claim being rejected
;; Returns: (ok true) on success, error code on failure
(define-public (deny-claim (policy-holder principal) (requested-payout uint))
  (let (
    (claim-identifier { policy-holder: policy-holder, requested-amount: requested-payout })
    (claim-details (unwrap! (map-get? submitted-claims claim-identifier) ERR-CLAIM-DOES-NOT-EXIST))
  )
    ;; Verify caller is protocol administrator
    (asserts! (is-eq tx-sender (var-get protocol-administrator)) ERR-UNAUTHORIZED-ACCESS)
    ;; Ensure claim is still pending
    (asserts! (is-eq (get claim-status claim-details) "pending") ERR-CLAIM-ALREADY-FINALIZED)
    ;; Verify claim is within review window
    (asserts! (< (- block-height (get submission-block claim-details)) claim-review-window) ERR-CLAIM-WINDOW-EXPIRED)
    ;; Update claim status to rejected
    (map-set submitted-claims claim-identifier 
      { claim-status: "rejected", submission-block: (get submission-block claim-details), disbursed-amount: u0 })
    ;; Log rejection event
    (print { 
      event: "claim-denied", 
      claimant: policy-holder, 
      rejected-amount: requested-payout 
    })
    (ok true)))

;; Public function: Process claim expiration if review window has passed
;; Parameters:
;;   - policy-holder: Address of the claimant
;;   - requested-payout: Amount in the claim to check
;; Returns: (ok true) if expired and updated, (ok false) if still valid
(define-public (process-expired-claim (policy-holder principal) (requested-payout uint))
  (let (
    (claim-identifier { policy-holder: policy-holder, requested-amount: requested-payout })
    (claim-details (unwrap! (map-get? submitted-claims claim-identifier) ERR-CLAIM-DOES-NOT-EXIST))
  )
    ;; Check if claim is pending and past review window
    (if (and (is-eq (get claim-status claim-details) "pending")
             (>= (- block-height (get submission-block claim-details)) claim-review-window))
        (begin
          ;; Mark claim as expired
          (map-set submitted-claims claim-identifier 
            { claim-status: "expired", submission-block: (get submission-block claim-details), disbursed-amount: u0 })
          ;; Log expiration event
          (print { 
            event: "claim-auto-expired", 
            claimant: policy-holder, 
            expired-amount: requested-payout 
          })
          (ok true))
        (ok false))))

;; Public function: Transfer protocol administration to new address
;; Parameters:
;;   - new-administrator: Principal to receive admin privileges
;; Returns: (ok true) on success, error code on failure
(define-public (transfer-administration (new-administrator principal))
  (begin
    ;; Verify caller is current administrator
    (asserts! (is-eq tx-sender (var-get protocol-administrator)) ERR-UNAUTHORIZED-ACCESS)
    ;; Prevent transfer to burn address
    (asserts! (not (is-eq new-administrator 'SP000000000000000000002Q6VF78)) ERR-INVALID-PRINCIPAL-ADDRESS)
    ;; Log ownership transfer
    (print { 
      event: "administration-transferred", 
      previous-admin: (var-get protocol-administrator), 
      new-admin: new-administrator 
    })
    ;; Update administrator
    (ok (var-set protocol-administrator new-administrator))))

;; Read-only function: Query current insurance pool balance
;; Returns: (ok total-stx-in-pool)
(define-read-only (get-total-pool-balance)
  (ok (var-get total-pool-funds)))

;; Read-only function: Check if address has active coverage
;; Parameters:
;;   - policy-holder: Address to check
;; Returns: true if coverage exists, false otherwise
(define-read-only (has-active-coverage (policy-holder principal))
  (is-some (map-get? active-coverage-policies policy-holder)))

;; Read-only function: Retrieve coverage amount for a policyholder
;; Parameters:
;;   - policy-holder: Address to query
;; Returns: (ok coverage-amount) or u0 if no coverage
(define-read-only (get-coverage-amount (policy-holder principal))
  (ok (default-to u0 (map-get? active-coverage-policies policy-holder))))

;; Read-only function: Retrieve full details of a submitted claim
;; Parameters:
;;   - policy-holder: Claimant address
;;   - requested-payout: Claim amount
;; Returns: (ok claim-details) or error if claim doesn't exist
(define-read-only (get-claim-details (policy-holder principal) (requested-payout uint))
  (match (map-get? submitted-claims { policy-holder: policy-holder, requested-amount: requested-payout })
    claim-record (ok { 
      claim-status: (get claim-status claim-record), 
      submission-block: (get submission-block claim-record), 
      disbursed-amount: (get disbursed-amount claim-record) 
    })
    ERR-CLAIM-DOES-NOT-EXIST))

;; Read-only function: Calculate pending rewards for a contributor
;; Parameters:
;;   - contributor: Address to calculate rewards for
;; Returns: (ok reward-amount) or u0 if not eligible
(define-read-only (calculate-pending-rewards (contributor principal))
  (match (map-get? pool-contributions contributor)
    contribution-data 
      (let (
        (blocks-since-contribution (- block-height (get contribution-block contribution-data)))
        (eligible-contribution (get total-contributed contribution-data))
      )
        (if (>= blocks-since-contribution reward-eligibility-period)
            (let (
              (reward-periods (/ blocks-since-contribution reward-eligibility-period))
              (reward-amount (/ (* eligible-contribution reward-calculation-rate reward-periods) u100))
            )
              (ok reward-amount))
            (ok u0)))
    (ok u0)))

;; Read-only function: Get contribution history for an address
;; Parameters:
;;   - contributor: Address to query
;; Returns: (ok contribution-record) or error if no contributions found
(define-read-only (get-contribution-history (contributor principal))
  (match (map-get? pool-contributions contributor)
    contribution-record (ok {
      total-contributed: (get total-contributed contribution-record),
      contribution-block: (get contribution-block contribution-record),
      rewards-claimed: (get rewards-claimed contribution-record)
    })
    ERR-NO-CONTRIBUTIONS-FOUND))

;; Read-only function: Get total rewards distributed by the protocol
;; Returns: (ok total-rewards-amount)
(define-read-only (get-total-rewards-distributed)
  (ok (var-get total-rewards-distributed)))