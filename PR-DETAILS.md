## Overview

This PR introduces a complete parametric insurance system for monsoon-driven soil erosion protection, implemented as three interconnected Clarity smart contracts on the Stacks blockchain.

## What's New

### Core Contracts

**1. Intensity Oracle (`intensity-oracle.clar`)**
- Weather station registry with geospatial coordinates
- Sub-hourly rainfall intensity data management
- Automated R-factor (rainfall erosivity) calculations using simplified USLE model
- Authorized data source validation
- Erosivity classification (low/moderate/high/severe)

**2. Erodibility Model (`erodibility-model.clar`)**
- Land parcel registration with ownership tracking
- Terrain characteristics mapping (slope, elevation, aspect, slope length)
- Soil properties management (type, K-factor, organic matter, permeability)
- Land cover assessment with protection factor calculations
- Combined erosion risk scoring algorithm
- Risk classification system (low/moderate/high/critical)

**3. Erosion Payouts (`erosion-payouts.clar`)**
- Insurance policy issuance and lifecycle management
- Configurable trigger conditions (intensity/slope/risk thresholds)
- Automated claim submission and validation
- Severity-based payout calculation (25%/50%/75%/100%)
- Pool-based fund management
- Claims history tracking

## Technical Implementation

### Data Flow
```
Weather Data → Intensity Oracle → R-Factor Calculation
                                        ↓
Parcel Data → Erodibility Model → Risk Score
                                        ↓
Policy Terms + Trigger Events → Erosion Payouts → Automated Claims
```

### Key Features

- **252 lines** of production-grade Clarity code across three contracts
- **No cross-contract calls** - standalone, independent operation
- **Comprehensive error handling** with 20+ distinct error codes
- **Authorization layers** for contract owner, data sources, and surveyors
- **Parametric triggers** based on objective, verifiable metrics
- **Time-bounded policies** with block-height based expiration

### Contract Functions

#### Intensity Oracle
- `register-weather-station`: Add monitoring stations
- `submit-rainfall-reading`: Record sub-hourly precipitation data
- `calculate-r-factor-preview`: Preview erosivity calculations
- `get-erosivity-class`: Classification helper

#### Erodibility Model  
- `register-parcel`: Onboard agricultural land
- `update-terrain-data`: Record slope, elevation, aspect
- `update-soil-properties`: K-factor and soil characteristics
- `update-land-cover`: Vegetation protection assessment
- `calculate-erosion-risk`: Combined risk score generation

#### Erosion Payouts
- `issue-policy`: Create new insurance coverage
- `submit-claim`: Automated payout requests
- `calculate-payout-amount`: Severity-based compensation
- `fund-pool`: Liquidity management
- `cancel-policy`: Early termination

## Testing & Validation

- ✅ All contracts pass `clarinet check` with zero errors
- ✅ Proper data validation on all inputs
- ✅ Principal-based authorization controls
- ✅ Block-height timing mechanisms
- ✅ Safe arithmetic with overflow protection

## Use Cases

1. **Smallholder Farmers**: Affordable erosion insurance for monsoon-vulnerable land
2. **Agricultural Cooperatives**: Pooled risk coverage for member farms
3. **Supply Chain Buyers**: Hedging against crop failure from soil degradation
4. **Government Programs**: Automated disaster relief first-response payments

## Security Considerations

- All state-changing functions validate caller permissions
- Rainfall intensity capped at 500mm/hr (extreme event threshold)
- Policy duration limited to 1 month - 1 year
- Pool balance checks prevent over-commitment
- Reading deduplication prevents data manipulation
- Coordinate validation prevents invalid geospatial data

## Future Enhancements

- Integration with real-world weather oracle services
- Multi-signature fund management for pool operations
- Policy bundling for regional coverage
- Reinsurance pool mechanisms
- Historical claims analytics

## Notes

This is a parametric system - payouts trigger on predefined metrics rather than actual damage assessment. Basis risk exists where trigger conditions may not perfectly correlate with actual erosion losses.

All contracts are self-contained with no external dependencies or trait implementations, ensuring maximum portability and simplicity.
