# Decentralized Insurance Protocol

A peer-to-peer insurance smart contract built on the Stacks blockchain that enables users to purchase coverage, file claims, and receive automated payouts from a shared insurance pool managed entirely on-chain.

## Overview

This protocol creates a decentralized insurance marketplace where participants can protect themselves against risks by pooling resources. The system includes coverage upgrades, contribution rewards, and automated claim processing with built-in governance mechanisms.

## Key Features

- **Coverage Acquisition**: Purchase insurance coverage by depositing STX into the shared pool
- **Coverage Upgrades**: Increase existing coverage without canceling current policies
- **Claim Submission**: File claims against active coverage for automated or admin-reviewed payouts
- **Contribution Rewards**: Earn passive rewards for keeping funds in the insurance pool
- **Automated Claim Processing**: Claims expire automatically if not reviewed within the specified window
- **Administrative Controls**: Protocol administrator can approve or deny claims with full transparency

## Contract Architecture

### State Variables

- `total-pool-funds`: Total STX held in the insurance pool
- `protocol-administrator`: Address authorized to approve/deny claims
- `total-rewards-distributed`: Cumulative rewards paid to pool contributors

### Data Structures

**active-coverage-policies**
Maps policyholder addresses to their insured amounts.

**submitted-claims**
Stores claim details including status (pending/approved/rejected/expired), submission block, and disbursed amount.

**pool-contributions**
Tracks each contributor's total contributions, contribution timestamp, and rewards claimed.

## Configuration Parameters

- **Claim Review Window**: 4,320 blocks (approximately 30 days at 10 minutes per block)
- **Reward Calculation Rate**: 5% per reward period
- **Reward Eligibility Period**: 2,160 blocks (approximately 15 days)

## Core Functions

### Coverage Management

**acquire-coverage**
```clarity
(acquire-coverage (coverage-amount uint))
```
Purchase new insurance coverage by depositing STX. The coverage amount serves as both the premium and the maximum claimable amount.

Requirements:
- Coverage amount must be greater than zero
- User must not have existing active coverage
- User must have sufficient STX balance

**upgrade-coverage**
```clarity
(upgrade-coverage (additional-coverage uint))
```
Add to existing coverage without canceling the current policy. Upgrade amount must be at least 10% of current coverage.

Requirements:
- User must have active coverage
- Additional coverage must be positive
- Upgrade amount must be at least 10% of existing coverage

### Claims Processing

**submit-claim**
```clarity
(submit-claim (requested-payout uint))
```
File a claim against active coverage. Claims enter a pending status awaiting administrator review.

Requirements:
- User must have active coverage
- Claim amount must be positive and not exceed coverage amount
- Pool must have sufficient funds

**approve-claim**
```clarity
(approve-claim (policy-holder principal) (requested-payout uint))
```
Administrator function to approve and process a pending claim. Automatically calculates and disburses the payout.

Requirements:
- Caller must be protocol administrator
- Claim must exist and be in pending status
- Claim must be within review window
- Pool must have sufficient funds

**deny-claim**
```clarity
(deny-claim (policy-holder principal) (requested-payout uint))
```
Administrator function to reject a pending claim.

Requirements:
- Caller must be protocol administrator
- Claim must exist and be in pending status
- Claim must be within review window

**process-expired-claim**
```clarity
(process-expired-claim (policy-holder principal) (requested-payout uint))
```
Mark claims as expired if they remain unprocessed beyond the review window. Can be called by anyone.

### Rewards System

**claim-contribution-rewards**
```clarity
(claim-contribution-rewards)
```
Claim earned rewards based on pool contributions. Rewards accumulate over time at a rate of 5% per eligibility period.

Requirements:
- User must have active coverage
- Minimum eligibility period must have elapsed (15 days)
- Pool must have sufficient funds for reward payout

Reward Calculation:
```
reward-periods = blocks-since-contribution / reward-eligibility-period
reward-amount = (contributed-amount × 5% × reward-periods)
```

### Administrative Functions

**transfer-administration**
```clarity
(transfer-administration (new-administrator principal))
```
Transfer protocol administrator privileges to a new address.

Requirements:
- Caller must be current administrator
- New administrator cannot be the burn address

## Read-Only Functions

**get-total-pool-balance**
Returns the current total balance of the insurance pool.

**has-active-coverage**
Check if an address has active insurance coverage.

**get-coverage-amount**
Retrieve the coverage amount for a specific policyholder.

**get-claim-details**
Get full details of a submitted claim including status, submission block, and disbursed amount.

**calculate-pending-rewards**
Calculate pending rewards for a contributor without claiming them.

**get-contribution-history**
Retrieve contribution history including total contributed, contribution block, and rewards claimed.

**get-total-rewards-distributed**
Get the cumulative amount of rewards distributed by the protocol.

## Error Codes

| Code | Constant | Description |
|------|----------|-------------|
| u100 | ERR-INVALID-AMOUNT | Invalid amount provided |
| u101 | ERR-INSUFFICIENT-POOL-BALANCE | Pool lacks sufficient funds |
| u102 | ERR-CLAIM-DOES-NOT-EXIST | Claim not found |
| u103 | ERR-UNAUTHORIZED-ACCESS | Caller lacks required permissions |
| u104 | ERR-COVERAGE-ALREADY-EXISTS | User already has active coverage |
| u105 | ERR-INVALID-PRINCIPAL-ADDRESS | Invalid principal address |
| u106 | ERR-NO-ACTIVE-COVERAGE | No active coverage found |
| u107 | ERR-AMOUNT-CANNOT-BE-ZERO | Amount must be greater than zero |
| u108 | ERR-CLAIM-ALREADY-FINALIZED | Claim already processed |
| u109 | ERR-INSURANCE-POOL-DEPLETED | Pool has insufficient funds |
| u110 | ERR-CLAIM-WINDOW-EXPIRED | Claim review window has passed |
| u111 | ERR-CLAIM-EXCEEDS-COVERAGE | Claim amount exceeds coverage |
| u112 | ERR-UPGRADE-AMOUNT-TOO-LOW | Upgrade amount below minimum |
| u113 | ERR-REWARDS-NOT-AVAILABLE | Rewards not yet available |
| u114 | ERR-NO-CONTRIBUTIONS-FOUND | No contribution record found |

## Events

The contract emits the following events for off-chain tracking:

- `coverage-purchased`: Emitted when new coverage is acquired
- `coverage-upgraded`: Emitted when coverage is increased
- `claim-submitted`: Emitted when a new claim is filed
- `claim-paid`: Emitted when a claim is approved and paid
- `claim-denied`: Emitted when a claim is rejected
- `claim-auto-expired`: Emitted when a claim expires automatically
- `rewards-claimed`: Emitted when contribution rewards are claimed
- `administration-transferred`: Emitted when admin privileges are transferred

## Usage Examples

### Purchasing Coverage

```clarity
(contract-call? .insurance-protocol acquire-coverage u1000000)
```
Purchase 1 STX worth of coverage.

### Upgrading Coverage

```clarity
(contract-call? .insurance-protocol upgrade-coverage u500000)
```
Add 0.5 STX to existing coverage.

### Filing a Claim

```clarity
(contract-call? .insurance-protocol submit-claim u800000)
```
Submit a claim for 0.8 STX.

### Claiming Rewards

```clarity
(contract-call? .insurance-protocol claim-contribution-rewards)
```
Claim accumulated rewards from pool contributions.

### Checking Coverage

```clarity
(contract-call? .insurance-protocol get-coverage-amount 'SP2J6ZY48GV1EZ5V2V5RB9MP66SW86PYKKNRV9EJ7)
```
Check the coverage amount for a specific address.

## Security Considerations

1. **Single Coverage Limit**: Users can only have one active coverage policy at a time
2. **Time-Based Rewards**: Rewards are calculated based on block height to prevent gaming
3. **Claim Review Window**: Claims automatically expire if not reviewed within 30 days
4. **Administrator Controls**: Only the designated administrator can approve/deny claims
5. **Minimum Upgrade Amount**: Upgrades must be at least 10% of current coverage to prevent spam
6. **Pool Solvency Checks**: All payouts verify pool has sufficient funds before processing

## Economic Model

### Pool Sustainability

The insurance pool maintains sustainability through:
- Premium collection from coverage purchases
- Partial payouts when pool is underfunded
- Time-locked reward eligibility periods
- Proportional reward calculations based on contribution size and duration

### Incentive Alignment

- Policyholders are incentivized to contribute more through rewards
- Longer commitment periods generate higher rewards
- Claim denials protect pool reserves
- Automated expiration prevents indefinite pending claims