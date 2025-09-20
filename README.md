# Micro-Lending Circle

A decentralized rotating savings and credit association (ROSCA) system built on the Stacks blockchain using Clarity smart contracts.

## Overview

The Micro-Lending Circle enables groups of trusted individuals to pool their money together and take turns receiving the entire pool amount. This traditional financial mechanism is digitized using smart contracts to ensure transparency, automation, and trust.

## How It Works

1. **Circle Creation**: A circle organizer creates a new lending circle with defined parameters
2. **Member Registration**: Trusted individuals join the circle by paying registration fees
3. **Contribution Phase**: Members make regular contributions to the shared pool
4. **Payout Rotation**: Members take turns receiving the pooled funds based on predetermined order
5. **Circle Completion**: The cycle completes when all members have received their payout

## Key Features

- **Transparent Operations**: All transactions and circle status are recorded on-chain
- **Automated Payouts**: Smart contract handles payout distribution automatically
- **Flexible Parameters**: Configurable contribution amounts, circle duration, and member limits
- **Member Management**: Secure member registration and contribution tracking
- **Emergency Controls**: Circle organizer can handle disputes and emergency situations

## Smart Contracts

### 1. Circle Manager Contract
- Creates and manages lending circles
- Handles member registration and circle parameters
- Manages circle lifecycle and status tracking

### 2. Lending Pool Contract
- Manages member contributions and pool accumulation
- Handles automated payout distribution to members
- Tracks contribution history and member standings

## Circle Parameters

- **Circle Size**: Number of members (typically 8-20)
- **Contribution Amount**: Fixed amount each member contributes per cycle
- **Payout Order**: Rotation sequence for receiving funds
- **Cycle Duration**: Time between payouts (e.g., monthly)
- **Registration Fee**: One-time fee to join the circle

## Usage Example

```clarity
;; Create a new 10-member circle with 1000 STX contributions
(contract-call? .circle-manager create-circle u10 u1000000000 u30)

;; Register as a member
(contract-call? .circle-manager register-member u1)

;; Make monthly contribution
(contract-call? .lending-pool contribute u1 u1000000000)
```

## Benefits

- **No Interest**: Members receive exactly what the group contributes
- **Forced Savings**: Regular contributions encourage disciplined saving
- **Community Building**: Strengthens trust within member groups
- **Financial Inclusion**: Provides access to lump sums without credit checks
- **Transparency**: All operations visible on the blockchain

## Security Features

- Member verification and registration controls
- Contribution amount validation
- Automated payout distribution
- Emergency pause functionality
- Circle completion verification

## Getting Started

1. Clone this repository
2. Install Clarinet: https://docs.hiro.so/clarinet
3. Run tests: `clarinet test`
4. Deploy to testnet: `clarinet deploy --testnet`

## Testing

The project includes comprehensive test suites for:
- Circle creation and management
- Member registration and contributions
- Payout distribution logic
- Error handling and edge cases

## License

MIT License - See LICENSE file for details

## Contributing

1. Fork the repository
2. Create a feature branch
3. Submit a pull request with tests

## Disclaimer

This is experimental software. Use at your own risk. Always test thoroughly on testnet before mainnet deployment.
