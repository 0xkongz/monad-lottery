import { loadFixture } from "@nomicfoundation/hardhat-toolbox-viem/network-helpers";
import { expect } from "chai";
import hre from "hardhat";
import { parseEther } from "viem";

describe("MonadLottery", function () {
  // We define a fixture to reuse the same setup in every test.
  async function deployMonadLotteryFixture() {
    const [owner, feeAddress, player1, player2] = await hre.viem.getWalletClients();
    const guessPrice = parseEther("0.01");

    const lottery = await hre.viem.deployContract("MonadLottery", [
      guessPrice,
      feeAddress.account.address
    ]);

    const publicClient = await hre.viem.getPublicClient();

    return {
      lottery,
      owner,
      feeAddress,
      player1,
      player2,
      guessPrice,
      publicClient,
    };
  }

  describe("Deployment", function () {
    it("Should set the right owner", async function () {
      const { lottery, owner } = await loadFixture(deployMonadLotteryFixture);

      expect(await lottery.read.owner()).to.equal(owner.account.address);
    });

    it("Should set the initial configuration correctly", async function () {
      const { lottery, feeAddress, guessPrice } = await loadFixture(deployMonadLotteryFixture);

      expect(await lottery.read.feeAddress()).to.equal(feeAddress.account.address);
      expect(await lottery.read.guessPrice()).to.equal(guessPrice);
      expect(await lottery.read.currentRound()).to.equal(0n);
      expect(await lottery.read.roundActive()).to.equal(false);
      expect(await lottery.read.feePercentage()).to.equal(1n); // Default 1%
      expect(await lottery.read.cooldownPeriod()).to.equal(60n); // Default 60 seconds
    });
  });

  describe("Configuration Updates", function () {
    it("Should allow owner to update fee percentage", async function () {
      const { lottery, owner } = await loadFixture(deployMonadLotteryFixture);

      const newFeePercentage = 5n; // 5%
      await lottery.write.updateFeePercentage([newFeePercentage]);

      expect(await lottery.read.feePercentage()).to.equal(newFeePercentage);
    });

    it("Should not allow fee percentage above 50%", async function () {
      const { lottery, owner } = await loadFixture(deployMonadLotteryFixture);

      await expect(
        lottery.write.updateFeePercentage([51n])
      ).to.be.rejectedWith("Fee percentage cannot exceed 50%");
    });

    it("Should allow owner to update cooldown period", async function () {
      const { lottery, owner } = await loadFixture(deployMonadLotteryFixture);

      const newCooldownPeriod = 120n; // 2 minutes
      await lottery.write.updateCooldownPeriod([newCooldownPeriod]);

      expect(await lottery.read.cooldownPeriod()).to.equal(newCooldownPeriod);
    });

    it("Should not allow cooldown period above 1 hour", async function () {
      const { lottery, owner } = await loadFixture(deployMonadLotteryFixture);

      await expect(
        lottery.write.updateCooldownPeriod([3601n])
      ).to.be.rejectedWith("Cooldown period cannot exceed 1 hour (3600 seconds)");
    });

    it("Should not allow non-owner to update configuration", async function () {
      const { lottery, player1 } = await loadFixture(deployMonadLotteryFixture);

      await expect(
        lottery.write.updateFeePercentage([5n], { account: player1.account })
      ).to.be.rejectedWith("Only owner can call this function");

      await expect(
        lottery.write.updateCooldownPeriod([120n], { account: player1.account })
      ).to.be.rejectedWith("Only owner can call this function");
    });
  });

  describe("Game Functionality", function () {
    it("Should allow owner to start the first round", async function () {
      const { lottery, owner } = await loadFixture(deployMonadLotteryFixture);

      await lottery.write.startNewRound();

      expect(await lottery.read.currentRound()).to.equal(1n);
      expect(await lottery.read.roundActive()).to.equal(true);
    });

    it("Should allow players to submit guesses with updated fee percentage", async function () {
      const { lottery, player1, guessPrice } = await loadFixture(deployMonadLotteryFixture);

      // Update fee percentage to 10%
      await lottery.write.updateFeePercentage([10n]);
      
      // Start the round
      await lottery.write.startNewRound();
      
      const guess = 50n;
      
      // Submit guess
      await lottery.write.submitGuess([guess], {
        value: guessPrice,
        account: player1.account
      });

      // Check if player's guess was recorded
      const playerGuesses = await lottery.read.getPlayerGuesses([1n, player1.account.address]) as bigint[];
      expect(playerGuesses.length).to.equal(1);
      expect(playerGuesses[0]).to.equal(guess);

      // Check prize pool (should be 90% of guess price with 10% fee)
      const prizePool = await lottery.read.prizePool();
      const expectedPrizeAmount = (guessPrice * 90n) / 100n;
      expect(prizePool).to.equal(expectedPrizeAmount);
    });

    it("Should enforce updated cooldown period", async function () {
      const { lottery, player1, guessPrice, publicClient } = await loadFixture(deployMonadLotteryFixture);

      // Update cooldown to 30 seconds
      await lottery.write.updateCooldownPeriod([30n]);
      
      // Start the round
      await lottery.write.startNewRound();

      // Submit first guess
      await lottery.write.submitGuess([50n], {
        value: guessPrice,
        account: player1.account
      });

      // Try to submit another guess immediately (should fail)
      await expect(
        lottery.write.submitGuess([60n], {
          value: guessPrice,
          account: player1.account
        })
      ).to.be.rejectedWith("Must wait for cooldown period between guesses");

      // Check remaining cooldown
      const remainingCooldown = await lottery.read.getRemainingCooldown([player1.account.address]);
      expect(remainingCooldown).to.be.greaterThan(0n);
      expect(remainingCooldown).to.be.lessThanOrEqual(30n);
    });

    it("Should get current configuration", async function () {
      const { lottery, guessPrice } = await loadFixture(deployMonadLotteryFixture);

      // Update some configuration
      await lottery.write.updateFeePercentage([5n]);
      await lottery.write.updateCooldownPeriod([120n]);

      const config = await lottery.read.getConfiguration();
      const [minNumber, maxNumber, feePercentage, cooldownPeriod, currentGuessPrice] = config;

      expect(minNumber).to.equal(1n);
      expect(maxNumber).to.equal(100n);
      expect(feePercentage).to.equal(5n);
      expect(cooldownPeriod).to.equal(120n);
      expect(currentGuessPrice).to.equal(guessPrice);
    });

    it("Should emit events when configuration is updated", async function () {
      const { lottery, publicClient } = await loadFixture(deployMonadLotteryFixture);

      // Update fee percentage
      const feeHash = await lottery.write.updateFeePercentage([10n]);
      await publicClient.waitForTransactionReceipt({ hash: feeHash });

      // Update cooldown period
      const cooldownHash = await lottery.write.updateCooldownPeriod([180n]);
      await publicClient.waitForTransactionReceipt({ hash: cooldownHash });

      // Check events (simplified verification)
      const feeEvents = await lottery.getEvents.FeePercentageUpdated();
      const cooldownEvents = await lottery.getEvents.CooldownPeriodUpdated();

      expect(feeEvents).to.have.lengthOf(1);
      expect(cooldownEvents).to.have.lengthOf(1);
    });
  });

  describe("Edge Cases", function () {
    it("Should handle zero cooldown period", async function () {
      const { lottery, player1, guessPrice } = await loadFixture(deployMonadLotteryFixture);

      // Set cooldown to 0 (no cooldown)
      await lottery.write.updateCooldownPeriod([0n]);
      
      // Start the round
      await lottery.write.startNewRound();

      // Submit multiple guesses immediately (should work with 0 cooldown)
      await lottery.write.submitGuess([50n], {
        value: guessPrice,
        account: player1.account
      });

      await lottery.write.submitGuess([60n], {
        value: guessPrice,
        account: player1.account
      });

      // Check that both guesses were recorded
      const playerGuesses = await lottery.read.getPlayerGuesses([1n, player1.account.address]) as bigint[];
      expect(playerGuesses.length).to.equal(2);
    });

    it("Should handle zero fee percentage", async function () {
      const { lottery, player1, guessPrice } = await loadFixture(deployMonadLotteryFixture);

      // Set fee to 0%
      await lottery.write.updateFeePercentage([0n]);
      
      // Start the round
      await lottery.write.startNewRound();

      // Submit guess
      await lottery.write.submitGuess([50n], {
        value: guessPrice,
        account: player1.account
      });

      // Check prize pool (should be 100% of guess price with 0% fee)
      const prizePool = await lottery.read.prizePool();
      expect(prizePool).to.equal(guessPrice);
    });
  });
});
