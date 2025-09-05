# 📊 RateFix - Dynamic Interest Rate Protocol

> 🚀 A DeFi protocol that dynamically adjusts interest rates based on on-chain liquidity and demand

## 🌟 Features

- 📈 **Dynamic Interest Rates**: Automatically adjusts based on utilization rates
- 💰 **Lending & Borrowing**: Supply assets to earn interest or borrow against collateral
- 🔒 **Collateralized Loans**: Secure borrowing with overcollateralization requirements
- ⚡ **Liquidation System**: Automatic liquidation for undercollateralized positions
- 🎯 **Optimal Utilization**: Interest rates optimize around 80% utilization target
- ⚡ **Flash Loans**: Borrow without collateral for single-transaction arbitrage and DeFi strategies

## 🏗️ Architecture

The protocol consists of liquidity pools where users can:
- **Supply assets** to earn yield
- **Borrow assets** using collateral
- **Liquidate** risky positions for rewards

### Interest Rate Model

```
If Utilization < 80%:
  Rate = 100 + (Utilization × 1900) / 8000

If Utilization >= 80%:  
  Rate = 2000 + ((Utilization - 8000) × 8000) / 2000
```

## 📋 Usage

### 🔧 Setup

1. Deploy the contract to Stacks testnet/mainnet
2. Create liquidity pools using `create-pool`
3. Start supplying and borrowing!

### 💡 Core Functions

#### For Pool Creators
```clarity
(create-pool asset-principal reserve-factor)
```

#### For Suppliers
```clarity
;; Supply assets to earn yield
(supply pool-id amount)

;; Withdraw your supplied assets
(withdraw pool-id amount)
```

#### For Borrowers
```clarity
;; Borrow with collateral (150% minimum ratio)
(borrow pool-id amount collateral-pool collateral-amount)

;; Repay your loan
(repay loan-id amount)
```

#### For Liquidators
```clarity
;; Liquidate undercollateralized positions
(liquidate loan-id)
```

#### For Flash Loan Users
```clarity
;; Borrow without collateral (0.5% fee)
(flash-loan pool-id amount)

;; Repay flash loan with fee
(repay-flash-loan nonce total-repayment)
```

### 🔍 Read-Only Functions

```clarity
;; Check current interest rate
(calculate-interest-rate pool-id)

;; Get pool information
(get-pool pool-id)

;; Check user positions
(get-user-supply user pool-id)
(get-user-borrow user pool-id)

;; Monitor loan health
(calculate-health-factor loan-id)

;; Flash loan utilities
(calculate-flash-loan-fee amount)
(get-flash-loan-state user nonce)
```

## ⚙️ Parameters

- **Optimal Utilization**: 80% (8000 basis points)
- **Liquidation Threshold**: 85% (8500 basis points)  
- **Minimum Collateral Ratio**: 150% (15000 basis points)
- **Interest Rate Range**: 1% - 100% (100-10000 basis points)
- **Flash Loan Fee**: 0.5% (50 basis points)

## 🔒 Security Features

- ✅ Owner-only pool creation
- ✅ Collateral ratio enforcement
- ✅ Health factor monitoring
- ✅ Automatic liquidation triggers
- ✅ Input validation on all functions

## 📊 Example Usage Scenario

1. **Alice** supplies 1000 STX to Pool #1 📥
2. **Bob** deposits 1500 STX as collateral and borrows 1000 STX from Pool #1 💰
3. Interest rate increases due to higher utilization 📈
4. **Charlie** liquidates Bob's position when health factor drops below 85% ⚡
5. **Dave** uses a flash loan to arbitrage rate differences between pools 🚀
6. **Alice** earns interest on her supplied STX over time 💎

## 🚨 Risk Warnings

- Smart contract risk
- Liquidation risk for borrowers
- Interest rate volatility
- Market risk on collateral assets

## 🔗 Contract Addresses

Deploy to your preferred Stacks network and update addresses here.

## 🤝 Contributing

1. Fork the repository
2. Create feature branch
3. Add tests for new functionality
4. Submit pull request

---

*Built with ❤️ on Stacks blockchain*
