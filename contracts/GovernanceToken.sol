// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import "@openzeppelin/contracts/token/ERC20/ERC20.sol";
import "@openzeppelin/contracts/access/Ownable.sol";
import "./ReputationNFT.sol";

/**
 * @title GovernanceToken
 * @dev ERC20 governance token for protocol decisions and rewards
 */
contract GovernanceToken is ERC20, Ownable {
    ReputationNFT public reputationNFT;

    struct Proposal {
        uint256 id;
        address proposer;
        string description;
        bytes callData;
        uint256 forVotes;
        uint256 againstVotes;
        uint256 startTime;
        uint256 endTime;
        bool executed;
        bool canceled;
        mapping(address => bool) hasVoted;
    }

    struct StakeInfo {
        uint256 amount;
        uint256 stakeTime;
        uint256 votingPower;
    }

    // Proposal ID counter
    uint256 private _proposalIdCounter;

    // Mapping from proposal ID to proposal
    mapping(uint256 => Proposal) public proposals;

    // Mapping from user to stake info
    mapping(address => StakeInfo) public stakes;

    // Total staked tokens
    uint256 public totalStaked;

    // Constants
    uint256 public constant PROPOSAL_THRESHOLD = 1000 * 10**18; // 1000 tokens to propose
    uint256 public constant VOTING_PERIOD = 3 days;
    uint256 public constant EXECUTION_DELAY = 1 days;
    uint256 public constant QUORUM = 10000 * 10**18; // 10k tokens minimum
    uint256 public constant STAKE_BONUS_MULTIPLIER = 120; // 1.2x voting power for stakers

    // Reward rates
    uint256 public constant LENDING_REWARD_RATE = 10 * 10**18; // 10 tokens per ETH lent
    uint256 public constant BORROWING_REWARD_RATE = 5 * 10**18; // 5 tokens per ETH borrowed
    uint256 public constant REPUTATION_MILESTONE_REWARD = 100 * 10**18; // 100 tokens per tier

    // Events
    event ProposalCreated(uint256 indexed proposalId, address indexed proposer, string description);
    event Voted(uint256 indexed proposalId, address indexed voter, bool support, uint256 weight);
    event ProposalExecuted(uint256 indexed proposalId);
    event ProposalCanceled(uint256 indexed proposalId);
    event Staked(address indexed user, uint256 amount);
    event Unstaked(address indexed user, uint256 amount);
    event RewardMinted(address indexed user, uint256 amount, string reason);

    constructor(address _reputationNFT) ERC20("TrustCircle Governance", "TCG") Ownable(msg.sender) {
        reputationNFT = ReputationNFT(_reputationNFT);
        _proposalIdCounter = 1;
        
        // Mint initial supply to owner
        _mint(msg.sender, 1000000 * 10**18); // 1M tokens
    }

    /**
     * @dev Stake tokens for voting power
     * @param amount Amount to stake
     */
    function stake(uint256 amount) external {
        require(amount > 0, "Amount must be positive");
        require(balanceOf(msg.sender) >= amount, "Insufficient balance");

        _transfer(msg.sender, address(this), amount);

        StakeInfo storage stakeInfo = stakes[msg.sender];
        stakeInfo.amount += amount;
        stakeInfo.stakeTime = block.timestamp;
        stakeInfo.votingPower = (stakeInfo.amount * STAKE_BONUS_MULTIPLIER) / 100;

        totalStaked += amount;

        emit Staked(msg.sender, amount);
    }

    /**
     * @dev Unstake tokens
     * @param amount Amount to unstake
     */
    function unstake(uint256 amount) external {
        StakeInfo storage stakeInfo = stakes[msg.sender];
        require(stakeInfo.amount >= amount, "Insufficient staked amount");

        stakeInfo.amount -= amount;
        stakeInfo.votingPower = (stakeInfo.amount * STAKE_BONUS_MULTIPLIER) / 100;
        totalStaked -= amount;

        _transfer(address(this), msg.sender, amount);

        emit Unstaked(msg.sender, amount);
    }

    /**
     * @dev Create a governance proposal
     * @param description Description of the proposal
     * @param callData Encoded function call to execute if passed
     */
    function createProposal(string memory description, bytes memory callData) 
        external 
        returns (uint256) 
    {
        require(getVotingPower(msg.sender) >= PROPOSAL_THRESHOLD, 
            "Insufficient voting power to propose");

        uint256 proposalId = _proposalIdCounter++;
        
        Proposal storage proposal = proposals[proposalId];
        proposal.id = proposalId;
        proposal.proposer = msg.sender;
        proposal.description = description;
        proposal.callData = callData;
        proposal.startTime = block.timestamp;
        proposal.endTime = block.timestamp + VOTING_PERIOD;
        proposal.executed = false;
        proposal.canceled = false;

        emit ProposalCreated(proposalId, msg.sender, description);

        return proposalId;
    }

    /**
     * @dev Vote on a proposal
     * @param proposalId ID of the proposal
     * @param support True for yes, false for no
     */
    function vote(uint256 proposalId, bool support) external {
        Proposal storage proposal = proposals[proposalId];
        require(block.timestamp >= proposal.startTime, "Voting not started");
        require(block.timestamp < proposal.endTime, "Voting ended");
        require(!proposal.hasVoted[msg.sender], "Already voted");
        require(!proposal.canceled, "Proposal canceled");

        uint256 votingPower = getVotingPower(msg.sender);
        require(votingPower > 0, "No voting power");

        proposal.hasVoted[msg.sender] = true;

        if (support) {
            proposal.forVotes += votingPower;
        } else {
            proposal.againstVotes += votingPower;
        }

        emit Voted(proposalId, msg.sender, support, votingPower);
    }

    /**
     * @dev Execute a passed proposal
     * @param proposalId ID of the proposal
     */
    function executeProposal(uint256 proposalId) external {
        Proposal storage proposal = proposals[proposalId];
        require(block.timestamp >= proposal.endTime, "Voting not ended");
        require(!proposal.executed, "Already executed");
        require(!proposal.canceled, "Proposal canceled");
        require(proposal.forVotes > proposal.againstVotes, "Proposal did not pass");
        require(proposal.forVotes >= QUORUM, "Quorum not reached");
        require(block.timestamp >= proposal.endTime + EXECUTION_DELAY, "Execution delay not passed");

        proposal.executed = true;

        // Execute the proposal (if callData is provided)
        if (proposal.callData.length > 0) {
            (bool success, ) = address(this).call(proposal.callData);
            require(success, "Proposal execution failed");
        }

        emit ProposalExecuted(proposalId);
    }

    /**
     * @dev Cancel a proposal (only proposer or owner)
     * @param proposalId ID of the proposal
     */
    function cancelProposal(uint256 proposalId) external {
        Proposal storage proposal = proposals[proposalId];
        require(msg.sender == proposal.proposer || msg.sender == owner(), 
            "Not authorized");
        require(!proposal.executed, "Already executed");
        require(!proposal.canceled, "Already canceled");

        proposal.canceled = true;

        emit ProposalCanceled(proposalId);
    }

    /**
     * @dev Get voting power of an address
     * @param user Address to check
     */
    function getVotingPower(address user) public view returns (uint256) {
        StakeInfo memory stakeInfo = stakes[user];
        uint256 baseBalance = balanceOf(user);
        
        // Staked tokens get bonus voting power
        return baseBalance + stakeInfo.votingPower;
    }

    /**
     * @dev Mint reward tokens for lending activity
     * @param lender Address of the lender
     * @param amount Amount lent
     */
    function rewardLending(address lender, uint256 amount) external onlyOwner {
        uint256 reward = (amount * LENDING_REWARD_RATE) / 1 ether;
        _mint(lender, reward);
        
        emit RewardMinted(lender, reward, "Lending");
    }

    /**
     * @dev Mint reward tokens for borrowing activity (responsible borrowing)
     * @param borrower Address of the borrower
     * @param amount Amount borrowed
     */
    function rewardBorrowing(address borrower, uint256 amount) external onlyOwner {
        uint256 reward = (amount * BORROWING_REWARD_RATE) / 1 ether;
        _mint(borrower, reward);
        
        emit RewardMinted(borrower, reward, "Borrowing");
    }

    /**
     * @dev Mint reward tokens for reputation milestone
     * @param user Address of the user
     */
    function rewardReputationMilestone(address user) external onlyOwner {
        _mint(user, REPUTATION_MILESTONE_REWARD);
        
        emit RewardMinted(user, REPUTATION_MILESTONE_REWARD, "Reputation Milestone");
    }

    /**
     * @dev Check if user has voted on a proposal
     * @param proposalId ID of the proposal
     * @param user Address to check
     */
    function hasVoted(uint256 proposalId, address user) external view returns (bool) {
        return proposals[proposalId].hasVoted[user];
    }

    /**
     * @dev Get proposal vote counts
     * @param proposalId ID of the proposal
     */
    function getProposalVotes(uint256 proposalId) 
        external 
        view 
        returns (uint256 forVotes, uint256 againstVotes) 
    {
        Proposal storage proposal = proposals[proposalId];
        return (proposal.forVotes, proposal.againstVotes);
    }

    /**
     * @dev Check if proposal passed
     * @param proposalId ID of the proposal
     */
    function didProposalPass(uint256 proposalId) external view returns (bool) {
        Proposal storage proposal = proposals[proposalId];
        return proposal.forVotes > proposal.againstVotes && 
               proposal.forVotes >= QUORUM &&
               block.timestamp >= proposal.endTime;
    }
}
