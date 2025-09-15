import { buildModule } from "@nomicfoundation/hardhat-ignition/modules";
import { parseEther } from "viem";

export default buildModule("MonadLotteryModule", (m) => {
  // Parameters for the lottery contract
  const guessPrice = m.getParameter("guessPrice", parseEther("0.01")); // 0.01 ETH per guess
  const feeAddress = m.getParameter("feeAddress", "0x41A232DB03cE4514bdd5Ce3412Bd7fC1eC31f8DA"); // Replace with actual fee address
  
  // Deploy the lottery contract
  const monadLottery = m.contract("MonadLottery", [guessPrice, feeAddress]);

  return { monadLottery };
});
