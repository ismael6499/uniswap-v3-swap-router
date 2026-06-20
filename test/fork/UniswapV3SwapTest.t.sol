// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {Test, console2} from "forge-std/Test.sol";
import {UniswapV3Swap} from "../../src/UniswapV3Swap.sol";
import {ReentrancyGuard} from "../../src/utils/ReentrancyGuard.sol";
import {IERC20} from "forge-std/interfaces/IERC20.sol";

/// @title UniswapV3SwapTest
/// @author Agustin Acosta
/// @notice Fork tests on Ethereum mainnet validating single-hop and multi-hop token swap executions.
contract UniswapV3SwapTest is Test {
    // ─── Mainnet Addresses ───────────────────────
    address constant WETH = 0xC02aaA39b223FE8D0A0e5C4F27eAD9083C756Cc2;
    address constant USDC = 0xA0b86991c6218b36c1d19D4a2e9Eb0cE3606eB48;
    address constant DAI = 0x6B175474E89094C44Da98b954EedeAC495271d0F;

    address constant SWAP_ROUTER = 0xE592427A0AEce92De3Edee1F18E0157C05861564;

    // ─── Fee Tiers ───────────────────────────────
    uint24 constant FEE_LOW = 500;     // 0.05%
    uint24 constant FEE_MEDIUM = 3000; // 0.30%

    // ─── Contracts ───────────────────────────────
    UniswapV3Swap swapContract;

    // ─── Actors ──────────────────────────────────
    address ALICE = makeAddr("alice");

    // ─── Setup ───────────────────────────────────
    function setUp() public {
        swapContract = new UniswapV3Swap(SWAP_ROUTER);

        // Fund Alice with assets
        deal(WETH, ALICE, 100e18);
        deal(DAI, ALICE, 500_000e18);
        deal(USDC, ALICE, 500_000e6);
    }

    // ═════════════════════════════════════════════════════════════════════
    // SUCCESS TESTS
    // ═════════════════════════════════════════════════════════════════════

    /// @notice Swap an exact amount of 1 WETH to get USDC (Single Hop Exact Input)
    function test_SwapExactInputSingle_Success() public {
        uint256 amountIn = 1e18; // 1 WETH

        vm.startPrank(ALICE);
        IERC20(WETH).approve(address(swapContract), amountIn);

        uint256 usdcBefore = IERC20(USDC).balanceOf(ALICE);

        uint256 amountOut =
            swapContract.swapExactInputSingle(WETH, USDC, FEE_MEDIUM, amountIn, 0);

        uint256 usdcAfter = IERC20(USDC).balanceOf(ALICE);
        vm.stopPrank();

        assertGt(amountOut, 0, "Should receive USDC output");
        assertEq(usdcAfter - usdcBefore, amountOut, "Alice USDC balance must increase by amountOut");
        console2.log("Swapped 1 WETH for USDC:", amountOut / 1e6);
    }

    /// @notice Swap WETH to get exactly 1,000 USDC (Single Hop Exact Output)
    function test_SwapExactOutputSingle_Success() public {
        uint256 amountOut = 1000e6; // 1000 USDC
        uint256 amountInMax = 5e18; // Maximum WETH to spend

        vm.startPrank(ALICE);
        IERC20(WETH).approve(address(swapContract), amountInMax);

        uint256 wethBefore = IERC20(WETH).balanceOf(ALICE);
        uint256 usdcBefore = IERC20(USDC).balanceOf(ALICE);

        uint256 amountIn =
            swapContract.swapExactOutputSingle(WETH, USDC, FEE_MEDIUM, amountOut, amountInMax);

        uint256 wethAfter = IERC20(WETH).balanceOf(ALICE);
        uint256 usdcAfter = IERC20(USDC).balanceOf(ALICE);
        vm.stopPrank();

        assertGt(amountIn, 0, "WETH spent must be greater than zero");
        assertLe(amountIn, amountInMax, "WETH spent must not exceed amountInMax");
        assertEq(wethBefore - wethAfter, amountIn, "WETH spent mismatch");
        assertEq(usdcAfter - usdcBefore, amountOut, "Did not receive exact USDC amount");
        console2.log("Spent WETH:", amountIn, "for 1,000 USDC");
    }

    /// @notice Multi-hop swap: DAI -> USDC -> WETH
    function test_SwapExactInputMultihop_Success() public {
        uint256 amountIn = 10_000e18; // 10,000 DAI

        // Path: DAI -> (0.05%) -> USDC -> (0.30%) -> WETH
        bytes memory path = abi.encodePacked(
            DAI, FEE_LOW, USDC, FEE_MEDIUM, WETH
        );

        vm.startPrank(ALICE);
        IERC20(DAI).approve(address(swapContract), amountIn);

        uint256 wethBefore = IERC20(WETH).balanceOf(ALICE);

        uint256 amountOut = swapContract.swapExactInputMultihop(path, amountIn, 0);

        uint256 wethAfter = IERC20(WETH).balanceOf(ALICE);
        vm.stopPrank();

        assertGt(amountOut, 0, "Should receive WETH output");
        assertEq(wethAfter - wethBefore, amountOut, "WETH balance must increase by amountOut");
        console2.log("Swapped 10,000 DAI for WETH via multi-hop:", amountOut);
    }

    // ═════════════════════════════════════════════════════════════════════
    // FUZZ TESTS
    // ═════════════════════════════════════════════════════════════════════

    /// @notice Fuzz test the swapExactInputSingle function with randomized amounts
    function testFuzz_SwapExactInputSingle_Success(uint256 _amountIn) public {
        _amountIn = bound(_amountIn, 0.01e18, 50e18); // 0.01 to 50 WETH

        vm.startPrank(ALICE);
        IERC20(WETH).approve(address(swapContract), _amountIn);

        uint256 usdcBefore = IERC20(USDC).balanceOf(ALICE);

        uint256 amountOut =
            swapContract.swapExactInputSingle(WETH, USDC, FEE_MEDIUM, _amountIn, 0);
        vm.stopPrank();

        assertGt(amountOut, 0);
        assertEq(IERC20(USDC).balanceOf(ALICE) - usdcBefore, amountOut);
    }

    // ═════════════════════════════════════════════════════════════════════
    // REVERT TESTS
    // ═════════════════════════════════════════════════════════════════════

    /// @notice Verify constructor reverts if zero address is passed
    function test_RevertWhen_ConstructorZeroAddress() public {
        vm.expectRevert(UniswapV3Swap.ZeroAddress.selector);
        new UniswapV3Swap(address(0));
    }

    /// @notice Verify swapExactInputSingle reverts on zero input amount
    function test_RevertWhen_SwapExactInputSingleZeroAmount() public {
        vm.startPrank(ALICE);
        vm.expectRevert(UniswapV3Swap.ZeroAmount.selector);
        swapContract.swapExactInputSingle(WETH, USDC, FEE_MEDIUM, 0, 0);
        vm.stopPrank();
    }

    /// @notice Verify swapExactOutputSingle reverts on zero output amount
    function test_RevertWhen_SwapExactOutputSingleZeroAmount() public {
        vm.startPrank(ALICE);
        vm.expectRevert(UniswapV3Swap.ZeroAmount.selector);
        swapContract.swapExactOutputSingle(WETH, USDC, FEE_MEDIUM, 0, 1000);
        vm.stopPrank();
    }

    /// @notice Verify swapExactInputMultihop reverts on zero input amount
    function test_RevertWhen_SwapExactInputMultihopZeroAmount() public {
        bytes memory path = abi.encodePacked(DAI, FEE_LOW, USDC);
        vm.startPrank(ALICE);
        vm.expectRevert(UniswapV3Swap.ZeroAmount.selector);
        swapContract.swapExactInputMultihop(path, 0, 0);
        vm.stopPrank();
    }

    /// @notice Verify swapExactInputSingle reverts when actual received amount is zero
    function test_RevertWhen_SwapExactInputSingle_ActualAmountZero() public {
        ZeroTransferToken mockToken = new ZeroTransferToken();
        vm.startPrank(ALICE);
        vm.expectRevert(UniswapV3Swap.ZeroAmount.selector);
        swapContract.swapExactInputSingle(address(mockToken), USDC, FEE_MEDIUM, 100, 0);
        vm.stopPrank();
    }

    /// @notice Verify swapExactOutputSingle reverts when actual maximum amount is zero
    function test_RevertWhen_SwapExactOutputSingle_ActualAmountZero() public {
        ZeroTransferToken mockToken = new ZeroTransferToken();
        vm.startPrank(ALICE);
        vm.expectRevert(UniswapV3Swap.ZeroAmount.selector);
        swapContract.swapExactOutputSingle(address(mockToken), USDC, FEE_MEDIUM, 100, 100);
        vm.stopPrank();
    }

    /// @notice Verify swapExactInputMultihop reverts when actual received amount is zero
    function test_RevertWhen_SwapExactInputMultihop_ActualAmountZero() public {
        ZeroTransferToken mockToken = new ZeroTransferToken();
        bytes memory path = abi.encodePacked(address(mockToken), FEE_LOW, USDC);
        vm.startPrank(ALICE);
        vm.expectRevert(UniswapV3Swap.ZeroAmount.selector);
        swapContract.swapExactInputMultihop(path, 100, 0);
        vm.stopPrank();
    }

    /// @notice Verify swapExactOutputSingle doesn't trigger refund if amount spent equals exact maximum amount allowed
    function test_SwapExactOutputSingle_NoRefund() public {
        uint256 amountOut = 1000e6; // 1000 USDC
        uint256 amountInMax = 5e18; // Maximum WETH to spend

        vm.startPrank(ALICE);
        IERC20(WETH).approve(address(swapContract), amountInMax);

        // Record the exact amount spent using a state snapshot rollback
        uint256 snapshot = vm.snapshot();
        uint256 exactAmountIn = swapContract.swapExactOutputSingle(WETH, USDC, FEE_MEDIUM, amountOut, amountInMax);
        vm.revertTo(snapshot);

        // Approve and swap again with the exact amount required
        IERC20(WETH).approve(address(swapContract), exactAmountIn);
        uint256 wethBefore = IERC20(WETH).balanceOf(ALICE);
        uint256 amountIn = swapContract.swapExactOutputSingle(WETH, USDC, FEE_MEDIUM, amountOut, exactAmountIn);
        uint256 wethAfter = IERC20(WETH).balanceOf(ALICE);
        vm.stopPrank();

        assertEq(amountIn, exactAmountIn, "Amount spent must be exactly the maximum");
        assertEq(wethBefore - wethAfter, exactAmountIn, "WETH spent mismatch");
    }

    /// @notice Verify ReentrancyGuard triggers a revert on reentrant swap attempts
    function test_RevertWhen_SwapReentrantCall() public {
        ReentrantSwapToken reentrantToken = new ReentrantSwapToken(address(swapContract));
        vm.startPrank(ALICE);
        vm.expectRevert(ReentrancyGuard.ReentrancyGuard__ReentrantCall.selector);
        swapContract.swapExactInputSingle(address(reentrantToken), USDC, FEE_MEDIUM, 100, 0);
        vm.stopPrank();
    }
}

contract ZeroTransferToken {
    function transferFrom(address, address, uint256) external pure returns (bool) {
        return true;
    }

    function balanceOf(address) external pure returns (uint256) {
        return 1000;
    }

    function approve(address, uint256) external pure returns (bool) {
        return true;
    }
}

contract ReentrantSwapToken {
    address private immutable target;
    bool private reentered;

    constructor(address _target) {
        target = _target;
    }

    function transferFrom(address, address, uint256) external returns (bool) {
        if (!reentered) {
            reentered = true;
            UniswapV3Swap(target).swapExactInputSingle(address(this), address(0), 3000, 100, 0);
        }
        return true;
    }

    function balanceOf(address) external pure returns (uint256) {
        return 1000;
    }

    function approve(address, uint256) external pure returns (bool) {
        return true;
    }
}
