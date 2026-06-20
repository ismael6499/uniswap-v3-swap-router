// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {IERC20} from "forge-std/interfaces/IERC20.sol";
import {ISwapRouter} from "@uniswap/v3-periphery/contracts/interfaces/ISwapRouter.sol";
import {ReentrancyGuard} from "./utils/ReentrancyGuard.sol";

/// @title Multi-Route Token Swap Interface for Uniswap V3 Protocols
/// @author Agustin Acosta
/// @notice Demonstrates secure, non-reentrant single-hop and multi-hop token swap execution on Uniswap V3.
/// @dev Directly interfaces with the Uniswap V3 Swap Router, handling slippage and Fee-on-Transfer mechanics.
contract UniswapV3Swap is ReentrancyGuard {
    // ═══════════════════════════════════════════════════════════════════════
    // STORAGE
    // ═══════════════════════════════════════════════════════════════════════

    /// @notice The Uniswap V3 Swap Router contract
    ISwapRouter public immutable ROUTER;

    // ═══════════════════════════════════════════════════════════════════════
    // CUSTOM ERRORS
    // ═══════════════════════════════════════════════════════════════════════

    /// @notice Thrown when a zero-value input or output amount is provided.
    error ZeroAmount();

    /// @notice Thrown when the swap router address is the zero address.
    error ZeroAddress();

    // ═══════════════════════════════════════════════════════════════════════
    // EVENTS
    // ═══════════════════════════════════════════════════════════════════════

    /// @notice Emitted upon successful execution of a swap transaction.
    event SwapExecuted(
        address indexed tokenIn,
        address indexed tokenOut,
        uint256 amountIn,
        uint256 amountOut
    );

    // ═══════════════════════════════════════════════════════════════════════
    // CONSTRUCTOR
    // ═══════════════════════════════════════════════════════════════════════

    /// @notice Initializes the swap interaction contract with the Uniswap V3 Swap Router.
    /// @param _router The address of the deployed SwapRouter.
    constructor(address _router) {
        if (_router == address(0)) {
            revert ZeroAddress();
        }
        ROUTER = ISwapRouter(_router);
    }

    // ═══════════════════════════════════════════════════════════════════════
    // EXACT INPUT SINGLE — Sell exact amount, get maximum output
    // ═══════════════════════════════════════════════════════════════════════

    /// @notice Swap an exact amount of tokenIn for the maximum possible amount of tokenOut
    /// @dev Handles Fee-on-Transfer tokens. Slippage control is enforced via amountOutMinimum.
    /// @param _tokenIn The token to sell
    /// @param _tokenOut The token to buy
    /// @param _fee The pool fee tier (500, 3000, or 10000)
    /// @param _amountIn The exact amount of tokenIn to swap
    /// @param _amountOutMinimum Minimum tokenOut to accept (slippage protection)
    /// @return amountOut The actual amount of tokenOut received
    function swapExactInputSingle(
        address _tokenIn,
        address _tokenOut,
        uint24 _fee,
        uint256 _amountIn,
        uint256 _amountOutMinimum
    ) external nonReentrant returns (uint256 amountOut) {
        if (_amountIn == 0) {
            revert ZeroAmount();
        }

        // Measure actual token amount received to handle fee-on-transfer tokens
        uint256 balanceBefore = IERC20(_tokenIn).balanceOf(address(this));
        IERC20(_tokenIn).transferFrom(msg.sender, address(this), _amountIn);
        uint256 actualAmountIn = IERC20(_tokenIn).balanceOf(address(this)) - balanceBefore;

        if (actualAmountIn == 0) {
            revert ZeroAmount();
        }

        // Approve router to spend tokenIn
        IERC20(_tokenIn).approve(address(ROUTER), actualAmountIn);

        ISwapRouter.ExactInputSingleParams memory params = ISwapRouter.ExactInputSingleParams({
            tokenIn: _tokenIn,
            tokenOut: _tokenOut,
            fee: _fee,
            recipient: msg.sender,
            deadline: block.timestamp,
            amountIn: actualAmountIn,
            amountOutMinimum: _amountOutMinimum,
            sqrtPriceLimitX96: 0
        });

        amountOut = ROUTER.exactInputSingle(params);

        // Reset approval
        IERC20(_tokenIn).approve(address(ROUTER), 0);

        emit SwapExecuted(_tokenIn, _tokenOut, actualAmountIn, amountOut);
    }

    // ═══════════════════════════════════════════════════════════════════════
    // EXACT OUTPUT SINGLE — Buy exact amount, spend minimum input
    // ═══════════════════════════════════════════════════════════════════════

    /// @notice Swap the minimum amount of tokenIn for an exact amount of tokenOut
    /// @dev Refunds any unspent tokenIn back to the caller.
    /// @param _tokenIn The token to sell
    /// @param _tokenOut The token to buy
    /// @param _fee The pool fee tier
    /// @param _amountOut The exact amount of tokenOut desired
    /// @param _amountInMaximum Maximum tokenIn willing to spend (slippage protection)
    /// @return amountIn The actual amount of tokenIn spent
    function swapExactOutputSingle(
        address _tokenIn,
        address _tokenOut,
        uint24 _fee,
        uint256 _amountOut,
        uint256 _amountInMaximum
    ) external nonReentrant returns (uint256 amountIn) {
        if (_amountOut == 0) {
            revert ZeroAmount();
        }

        // Measure actual token amount received to handle fee-on-transfer tokens
        uint256 balanceBefore = IERC20(_tokenIn).balanceOf(address(this));
        IERC20(_tokenIn).transferFrom(msg.sender, address(this), _amountInMaximum);
        uint256 actualAmountInMaximum = IERC20(_tokenIn).balanceOf(address(this)) - balanceBefore;

        if (actualAmountInMaximum == 0) {
            revert ZeroAmount();
        }

        // Approve router to spend tokenIn
        IERC20(_tokenIn).approve(address(ROUTER), actualAmountInMaximum);

        ISwapRouter.ExactOutputSingleParams memory params = ISwapRouter.ExactOutputSingleParams({
            tokenIn: _tokenIn,
            tokenOut: _tokenOut,
            fee: _fee,
            recipient: msg.sender,
            deadline: block.timestamp,
            amountOut: _amountOut,
            amountInMaximum: actualAmountInMaximum,
            sqrtPriceLimitX96: 0
        });

        amountIn = ROUTER.exactOutputSingle(params);

        // Reset approval
        IERC20(_tokenIn).approve(address(ROUTER), 0);

        // Refund unspent tokenIn back to the caller
        if (amountIn < actualAmountInMaximum) {
            IERC20(_tokenIn).transfer(msg.sender, actualAmountInMaximum - amountIn);
        }

        emit SwapExecuted(_tokenIn, _tokenOut, amountIn, _amountOut);
    }

    // ═══════════════════════════════════════════════════════════════════════
    // EXACT INPUT MULTI-HOP — Chain multiple pools together
    // ═══════════════════════════════════════════════════════════════════════

    /// @notice Multi-hop swap: chain multiple pools for better routing
    /// @dev Path is ABI-encoded as: abi.encodePacked(tokenA, fee1, tokenB, fee2, tokenC)
    /// @param _path The encoded swap path (tokens and pool fee tiers)
    /// @param _amountIn The exact amount of the first token to swap
    /// @param _amountOutMinimum Minimum of the final token to receive (slippage protection)
    /// @return amountOut The actual amount of the final token received
    function swapExactInputMultihop(
        bytes calldata _path,
        uint256 _amountIn,
        uint256 _amountOutMinimum
    ) external nonReentrant returns (uint256 amountOut) {
        if (_amountIn == 0) {
            revert ZeroAmount();
        }

        // Extract the first token (tokenIn) from the path (first 20 bytes)
        address tokenIn;
        assembly {
            tokenIn := shr(96, calldataload(_path.offset))
        }

        // Measure actual token amount received to handle fee-on-transfer tokens
        uint256 balanceBefore = IERC20(tokenIn).balanceOf(address(this));
        IERC20(tokenIn).transferFrom(msg.sender, address(this), _amountIn);
        uint256 actualAmountIn = IERC20(tokenIn).balanceOf(address(this)) - balanceBefore;

        if (actualAmountIn == 0) {
            revert ZeroAmount();
        }

        // Approve router to spend tokenIn
        IERC20(tokenIn).approve(address(ROUTER), actualAmountIn);

        ISwapRouter.ExactInputParams memory params = ISwapRouter.ExactInputParams({
            path: _path,
            recipient: msg.sender,
            deadline: block.timestamp,
            amountIn: actualAmountIn,
            amountOutMinimum: _amountOutMinimum
        });

        amountOut = ROUTER.exactInput(params);

        // Reset approval
        IERC20(tokenIn).approve(address(ROUTER), 0);

        emit SwapExecuted(tokenIn, address(0), actualAmountIn, amountOut);
    }
}
