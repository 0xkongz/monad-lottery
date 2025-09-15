// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

contract MonadLottery {
    // State variables
    address public owner;
    address public feeAddress;
    uint256 public constant MIN_NUMBER = 1;
    uint256 public constant MAX_NUMBER = 100; // Changed from 10000 to 100
    uint256 public feePercentage = 1; // 1% to fee address, 99% to prize pool (now mutable)
    uint256 public cooldownPeriod = 60; // 1 minute cooldown in seconds (now mutable)
    
    uint256 public currentRound;
    uint256 public guessPrice;
    uint256 public prizePool;
    uint256 public winningNumber;
    bool public roundActive;
    
    // Round tracking
    mapping(uint256 => mapping(address => uint256[])) public roundGuesses;
    mapping(uint256 => address[]) public roundParticipants;
    mapping(uint256 => uint256) public roundPrizePools;
    mapping(uint256 => address) public roundWinners;
    mapping(uint256 => uint256) public roundWinningNumbers;
    
    // Cooldown tracking
    mapping(address => uint256) public lastGuessTime;
    
    // Events
    event RoundStarted(uint256 indexed round, uint256 winningNumber);
    event GuessSubmitted(uint256 indexed round, address indexed player, uint256 guess, uint256 fee);
    event RoundWon(uint256 indexed round, address indexed winner, uint256 prize, uint256 winningNumber);
    event FeesCollected(address indexed feeAddress, uint256 amount);
    event GuessPriceUpdated(uint256 newPrice);
    event FeeAddressUpdated(address newFeeAddress);
    event FeePercentageUpdated(uint256 newFeePercentage);
    event CooldownPeriodUpdated(uint256 newCooldownPeriod);
    
    // Modifiers
    modifier onlyOwner() {
        require(msg.sender == owner, "Only owner can call this function");
        _;
    }
    
    modifier roundIsActive() {
        require(roundActive, "No active round");
        _;
    }
    
    modifier roundIsNotActive() {
        require(!roundActive, "Round is already active");
        _;
    }
    
    constructor(uint256 _guessPrice, address _feeAddress) {
        owner = msg.sender;
        guessPrice = _guessPrice;
        feeAddress = _feeAddress;
        currentRound = 0;
        roundActive = false;
    }
    
    // Start the first round (only owner can start the very first round)
    function startNewRound() external onlyOwner roundIsNotActive {
        require(currentRound == 0, "Only the first round can be started manually. Subsequent rounds start automatically.");
        
        currentRound++;
        winningNumber = _generateRandomNumber();
        roundActive = true;
        prizePool = 0;
        
        emit RoundStarted(currentRound, winningNumber);
    }
    
    // Players submit their guesses
    function submitGuess(uint256 _guess) external payable roundIsActive {
        require(msg.value == guessPrice, "Incorrect guess fee");
        require(_guess >= MIN_NUMBER && _guess <= MAX_NUMBER, "Guess must be between 1 and 100");
        
        // Check cooldown period
        require(
            block.timestamp >= lastGuessTime[msg.sender] + cooldownPeriod, 
            "Must wait for cooldown period between guesses"
        );
        
        // Update last guess time
        lastGuessTime[msg.sender] = block.timestamp;
        
        // Add guess to current round
        roundGuesses[currentRound][msg.sender].push(_guess);
        
        // Add participant if first guess in this round
        if (roundGuesses[currentRound][msg.sender].length == 1) {
            roundParticipants[currentRound].push(msg.sender);
        }
        
        // Calculate fees
        uint256 feeAmount = (msg.value * feePercentage) / 100;
        uint256 prizeAmount = msg.value - feeAmount;
        
        // Update prize pool
        prizePool += prizeAmount;
        
        // Send fee to fee address
        if (feeAmount > 0) {
            payable(feeAddress).transfer(feeAmount);
            emit FeesCollected(feeAddress, feeAmount);
        }
        
        emit GuessSubmitted(currentRound, msg.sender, _guess, msg.value);
        
        // Check if this guess wins
        if (_guess == winningNumber) {
            _endRound(msg.sender);
        }
    }
    
    // Internal function to end the round
    function _endRound(address winner) internal {
        require(roundActive, "Round is not active");
        
        uint256 prize = prizePool;
        uint256 completedRound = currentRound;
        uint256 completedWinningNumber = winningNumber;
        
        // Record round data
        roundPrizePools[currentRound] = prize;
        roundWinners[currentRound] = winner;
        roundWinningNumbers[currentRound] = winningNumber;
        
        // Reset prize pool
        prizePool = 0;
        
        // Send prize to winner
        if (prize > 0) {
            payable(winner).transfer(prize);
        }
        
        emit RoundWon(completedRound, winner, prize, completedWinningNumber);
        
        // Automatically start next round
        _startNextRound();
    }
    
    // Internal function to start the next round automatically
    function _startNextRound() internal {
        currentRound++;
        winningNumber = _generateRandomNumber();
        roundActive = true;
        // prizePool is already reset to 0 in _endRound
        
        emit RoundStarted(currentRound, winningNumber);
    }
    
    // Generate pseudo-random number (Note: This is not truly random and shouldn't be used in production)
    function _generateRandomNumber() internal view returns (uint256) {
        return uint256(keccak256(abi.encodePacked(
            block.timestamp,
            block.prevrandao,
            block.number,
            msg.sender,
            currentRound
        ))) % MAX_NUMBER + MIN_NUMBER;
    }
    
    // Owner functions
    function updateGuessPrice(uint256 _newPrice) external onlyOwner {
        require(_newPrice > 0, "Guess price must be greater than 0");
        guessPrice = _newPrice;
        emit GuessPriceUpdated(_newPrice);
    }
    
    function updateFeeAddress(address _newFeeAddress) external onlyOwner {
        require(_newFeeAddress != address(0), "Fee address cannot be zero address");
        feeAddress = _newFeeAddress;
        emit FeeAddressUpdated(_newFeeAddress);
    }
    
    function updateFeePercentage(uint256 _newFeePercentage) external onlyOwner {
        require(_newFeePercentage <= 50, "Fee percentage cannot exceed 50%");
        feePercentage = _newFeePercentage;
        emit FeePercentageUpdated(_newFeePercentage);
    }
    
    function updateCooldownPeriod(uint256 _newCooldownPeriod) external onlyOwner {
        require(_newCooldownPeriod <= 3600, "Cooldown period cannot exceed 1 hour (3600 seconds)");
        cooldownPeriod = _newCooldownPeriod;
        emit CooldownPeriodUpdated(_newCooldownPeriod);
    }
    
    function emergencyEndRound() external onlyOwner roundIsActive {
        roundActive = false;
        // In emergency, refund the prize pool to owner for redistribution
        if (prizePool > 0) {
            uint256 amount = prizePool;
            prizePool = 0;
            payable(owner).transfer(amount);
        }
        // Note: Emergency end does NOT automatically start a new round
        // Owner must manually restart if needed
    }
    
    // Restart the lottery after emergency stop (only owner)
    function emergencyRestart() external onlyOwner roundIsNotActive {
        require(currentRound > 0, "Use startNewRound() to start the first round");
        
        currentRound++;
        winningNumber = _generateRandomNumber();
        roundActive = true;
        prizePool = 0;
        
        emit RoundStarted(currentRound, winningNumber);
    }
    
    // View functions
    function getCurrentRoundInfo() external view returns (
        uint256 round,
        bool active,
        uint256 prize,
        uint256 price,
        uint256 participantCount
    ) {
        return (
            currentRound,
            roundActive,
            prizePool,
            guessPrice,
            roundParticipants[currentRound].length
        );
    }
    
    function getPlayerGuesses(uint256 round, address player) external view returns (uint256[] memory) {
        return roundGuesses[round][player];
    }
    
    function getRoundParticipants(uint256 round) external view returns (address[] memory) {
        return roundParticipants[round];
    }
    
    function getRoundHistory(uint256 round) external view returns (
        uint256 prizePool_,
        address winner,
        uint256 winningNumber_,
        uint256 participantCount
    ) {
        return (
            roundPrizePools[round],
            roundWinners[round],
            roundWinningNumbers[round],
            roundParticipants[round].length
        );
    }
    
    // Get remaining cooldown time for a player
    function getRemainingCooldown(address player) external view returns (uint256) {
        if (lastGuessTime[player] == 0) {
            return 0; // No previous guess
        }
        
        uint256 elapsed = block.timestamp - lastGuessTime[player];
        if (elapsed >= cooldownPeriod) {
            return 0; // Cooldown expired
        }
        
        return cooldownPeriod - elapsed; // Remaining cooldown time
    }
    
    // Get current configuration
    function getConfiguration() external view returns (
        uint256 minNumber,
        uint256 maxNumber,
        uint256 feePercentage_,
        uint256 cooldownPeriod_,
        uint256 guessPrice_
    ) {
        return (
            MIN_NUMBER,
            MAX_NUMBER,
            feePercentage,
            cooldownPeriod,
            guessPrice
        );
    }
    
    // Allow contract to receive Ether
    receive() external payable {
        // Funds sent directly to contract go to prize pool
        prizePool += msg.value;
    }
    
    fallback() external payable {
        // Funds sent directly to contract go to prize pool
        prizePool += msg.value;
    }
}