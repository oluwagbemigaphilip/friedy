// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import "./LendingPool.sol";
import "./ReputationNFT.sol";
import "@openzeppelin/contracts/access/Ownable.sol";
import "@openzeppelin/contracts/utils/ReentrancyGuard.sol";

/**
 * @title CreditDelegation
 * @dev Allow high-reputation users to delegate borrowing power to trusted addresses
 */
contract CreditDelegation is Ownable, ReentrancyGuard {
    LendingPool public lendingPool;
    ReputationNFT public reputationNFT;

    struct Delegation {
        address delegator;
        address delegatee;
        uint256 amount;
        uint256 amountUsed;
        uint256 expiryTime;
        bool active;
    }

    // Delegation ID counter
    uint256 private _delegationIdCounter;

    // Mapping from delegation ID to delegation data
    mapping(uint256 => Delegation) public delegations;

    // Mapping from delegator => delegatee => delegation ID
    mapping(address => mapping(address => uint256)) public activeDelegations;

    // Mapping from delegator to all their delegation IDs
    mapping(address => uint256[]) public delegatorDelegations;

    // Mapping from delegatee to delegations they've received
    mapping(address => uint256[]) public delegateeDelegations;

    // Constants
    uint256 public constant MIN_DELEGATOR_REPUTATION = 300; // Gold tier minimum
    uint256 public constant MIN_DELEGATION_DURATION = 7 days;
    uint256 public constant MAX_DELEGATION_DURATION = 180 days;

    // Events
    event CreditDelegated(
        uint256 indexed delegationId,
        address indexed delegator,
        address indexed delegatee,
        uint256 amount,
        uint256 expiryTime
    );
    event DelegationRevoked(uint256 indexed delegationId);
    event DelegatedCreditUsed(
        uint256 indexed delegationId,
        uint256 loanId,
        uint256 amount
    );

    constructor(address _lendingPool, address _reputationNFT) Ownable(msg.sender) {
        lendingPool = LendingPool(payable(_lendingPool));
        reputationNFT = ReputationNFT(_reputationNFT);
        _delegationIdCounter = 1;
    }

    /**
     * @dev Delegate credit to another user
     * @param delegatee Address to delegate to
     * @param amount Amount of credit to delegate
     * @param duration Duration in days
     */
    function delegateCredit(
        address delegatee,
        uint256 amount,
        uint256 duration
    ) external nonReentrant returns (uint256) {
        require(delegatee != address(0), "Invalid delegatee");
        require(delegatee != msg.sender, "Cannot delegate to self");
        require(amount > 0, "Amount must be positive");
        require(duration >= MIN_DELEGATION_DURATION / 1 days && 
                duration <= MAX_DELEGATION_DURATION / 1 days, 
                "Invalid duration");

        // Check delegator has sufficient reputation
        uint256 reputation = reputationNFT.getReputationScore(msg.sender);
        require(reputation >= MIN_DELEGATOR_REPUTATION, "Insufficient reputation to delegate");

        // Check delegatee has reputation NFT
        uint256 delegateeReputation = reputationNFT.getReputationScore(delegatee);
        require(delegateeReputation > 0, "Delegatee has no reputation NFT");

        // Check delegator has sufficient available credit
        uint256 borrowingLimit = lendingPool.getBorrowingLimit(msg.sender);
        uint256 totalDelegated = _getTotalActiveDelegations(msg.sender);
        
        require(amount <= borrowingLimit - totalDelegated, "Insufficient available credit");

        // Revoke existing delegation to this delegatee if any
        uint256 existingId = activeDelegations[msg.sender][delegatee];
        if (existingId != 0 && delegations[existingId].active) {
            _revokeDelegation(existingId);
        }

        uint256 delegationId = _delegationIdCounter++;
        uint256 expiryTime = block.timestamp + (duration * 1 days);

        delegations[delegationId] = Delegation({
            delegator: msg.sender,
            delegatee: delegatee,
            amount: amount,
            amountUsed: 0,
            expiryTime: expiryTime,
            active: true
        });

        activeDelegations[msg.sender][delegatee] = delegationId;
        delegatorDelegations[msg.sender].push(delegationId);
        delegateeDelegations[delegatee].push(delegationId);

        emit CreditDelegated(delegationId, msg.sender, delegatee, amount, expiryTime);

        return delegationId;
    }

    /**
     * @dev Revoke a delegation
     * @param delegationId ID of the delegation to revoke
     */
    function revokeDelegation(uint256 delegationId) external {
        Delegation storage delegation = delegations[delegationId];
        require(delegation.delegator == msg.sender, "Not the delegator");
        require(delegation.active, "Delegation not active");

        _revokeDelegation(delegationId);
    }

    /**
     * @dev Internal function to revoke delegation
     */
    function _revokeDelegation(uint256 delegationId) internal {
        Delegation storage delegation = delegations[delegationId];
        delegation.active = false;
        
        activeDelegations[delegation.delegator][delegation.delegatee] = 0;

        emit DelegationRevoked(delegationId);
    }

    /**
     * @dev Borrow using delegated credit
     * @param amount Amount to borrow
     * @param duration Loan duration in days
     * @param delegator Address of the delegator
     */
    function borrowDelegated(
        uint256 amount,
        uint256 duration,
        address delegator
    ) external nonReentrant returns (uint256) {
        uint256 delegationId = activeDelegations[delegator][msg.sender];
        require(delegationId != 0, "No active delegation");

        Delegation storage delegation = delegations[delegationId];
        require(delegation.active, "Delegation not active");
        require(block.timestamp < delegation.expiryTime, "Delegation expired");
        require(delegation.amountUsed + amount <= delegation.amount, "Exceeds delegated amount");

        // Update delegation usage
        delegation.amountUsed += amount;

        // Borrow from lending pool
        uint256 loanId = lendingPool.borrow(amount, duration);

        // If delegation fully used, deactivate it
        if (delegation.amountUsed >= delegation.amount) {
            delegation.active = false;
        }

        emit DelegatedCreditUsed(delegationId, loanId, amount);

        return loanId;
    }

    /**
     * @dev Get available delegated credit for a delegatee from a specific delegator
     * @param delegator Address of the delegator
     * @param delegatee Address of the delegatee
     */
    function getDelegatedAmount(address delegator, address delegatee) 
        external 
        view 
        returns (uint256) 
    {
        uint256 delegationId = activeDelegations[delegator][delegatee];
        if (delegationId == 0) return 0;

        Delegation memory delegation = delegations[delegationId];
        if (!delegation.active || block.timestamp >= delegation.expiryTime) {
            return 0;
        }

        return delegation.amount - delegation.amountUsed;
    }

    /**
     * @dev Get all active delegations for a delegator
     * @param delegator Address of the delegator
     */
    function getActiveDelegations(address delegator) 
        external 
        view 
        returns (uint256[] memory) 
    {
        uint256[] memory allDelegations = delegatorDelegations[delegator];
        uint256 activeCount = 0;

        // Count active delegations
        for (uint256 i = 0; i < allDelegations.length; i++) {
            if (delegations[allDelegations[i]].active && 
                block.timestamp < delegations[allDelegations[i]].expiryTime) {
                activeCount++;
            }
        }

        // Create array of active delegation IDs
        uint256[] memory activeDelegationIds = new uint256[](activeCount);
        uint256 index = 0;

        for (uint256 i = 0; i < allDelegations.length; i++) {
            if (delegations[allDelegations[i]].active && 
                block.timestamp < delegations[allDelegations[i]].expiryTime) {
                activeDelegationIds[index] = allDelegations[i];
                index++;
            }
        }

        return activeDelegationIds;
    }

    /**
     * @dev Get all delegations received by a delegatee
     * @param delegatee Address of the delegatee
     */
    function getReceivedDelegations(address delegatee) 
        external 
        view 
        returns (uint256[] memory) 
    {
        uint256[] memory allDelegations = delegateeDelegations[delegatee];
        uint256 activeCount = 0;

        // Count active delegations
        for (uint256 i = 0; i < allDelegations.length; i++) {
            if (delegations[allDelegations[i]].active && 
                block.timestamp < delegations[allDelegations[i]].expiryTime) {
                activeCount++;
            }
        }

        // Create array of active delegation IDs
        uint256[] memory activeDelegationIds = new uint256[](activeCount);
        uint256 index = 0;

        for (uint256 i = 0; i < allDelegations.length; i++) {
            if (delegations[allDelegations[i]].active && 
                block.timestamp < delegations[allDelegations[i]].expiryTime) {
                activeDelegationIds[index] = allDelegations[i];
                index++;
            }
        }

        return activeDelegationIds;
    }

    /**
     * @dev Get total active delegations for a delegator
     */
    function _getTotalActiveDelegations(address delegator) internal view returns (uint256) {
        uint256[] memory allDelegations = delegatorDelegations[delegator];
        uint256 total = 0;

        for (uint256 i = 0; i < allDelegations.length; i++) {
            Delegation memory delegation = delegations[allDelegations[i]];
            if (delegation.active && block.timestamp < delegation.expiryTime) {
                total += delegation.amount - delegation.amountUsed;
            }
        }

        return total;
    }

    /**
     * @dev Get total credit available to a delegatee from all delegators
     * @param delegatee Address of the delegatee
     */
    function getTotalAvailableCredit(address delegatee) external view returns (uint256) {
        uint256[] memory allDelegations = delegateeDelegations[delegatee];
        uint256 total = 0;

        for (uint256 i = 0; i < allDelegations.length; i++) {
            Delegation memory delegation = delegations[allDelegations[i]];
            if (delegation.active && block.timestamp < delegation.expiryTime) {
                total += delegation.amount - delegation.amountUsed;
            }
        }

        return total;
    }

    /**
     * @dev Check if a delegation is valid and active
     * @param delegationId ID of the delegation
     */
    function isDelegationActive(uint256 delegationId) external view returns (bool) {
        Delegation memory delegation = delegations[delegationId];
        return delegation.active && block.timestamp < delegation.expiryTime;
    }
}
