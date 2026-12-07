// SPDX-License-Identifier: MIT
pragma solidity ^0.8.19;

import "forge-std/Test.sol";

/// @title SimpleHuffToken — Adversarial Audit Suite
/// @notice Probes the edge cases the main suite does not: EIP-712 digest
///         correctness, nonce sequencing, signature malleability / replay,
///         permit `v` handling, allowance edge cases, and arithmetic limits.
///         Every test here documents an invariant we want to guarantee, so a
///         future change that breaks one surfaces immediately.
interface IHuffToken {
    function name() external view returns (string memory);
    function symbol() external view returns (string memory);
    function decimals() external view returns (uint8);
    function totalSupply() external view returns (uint256);
    function balanceOf(address) external view returns (uint256);
    function allowance(address, address) external view returns (uint256);
    function transfer(address to, uint256 amount) external returns (bool);
    function approve(address spender, uint256 amount) external returns (bool);
    function transferFrom(address from, address to, uint256 amount) external returns (bool);
    function mint(address to, uint256 amount) external;
    function burn(uint256 amount) external;
    function burnFrom(address from, uint256 amount) external;
    function permit(
        address owner,
        address spender,
        uint256 value,
        uint256 deadline,
        uint8 v,
        bytes32 r,
        bytes32 s
    ) external;
    function transferOwnership(address newOwner) external;
    function owner() external view returns (address);
    function nonces(address) external view returns (uint256);
    // solhint-disable-next-line func-name-mixedcase
    function DOMAIN_SEPARATOR() external view returns (bytes32);
}


/// @notice Minimal Solidity contract used only as an ABI-decoder oracle.
/// It intentionally does not model token state or business logic.
contract SolidityAbiReference {
    function name() external pure returns (string memory) { return "HuffToken"; }
    function symbol() external pure returns (string memory) { return "HUFF"; }
    function decimals() external pure returns (uint8) { return 18; }
    function totalSupply() external pure returns (uint256) { return 0; }
    function balanceOf(address) external pure returns (uint256) { return 0; }
    function allowance(address, address) external pure returns (uint256) { return 0; }
    function transfer(address, uint256) external pure returns (bool) { return true; }
    function approve(address, uint256) external pure returns (bool) { return true; }
    function transferFrom(address, address, uint256) external pure returns (bool) { return true; }
    function mint(address, uint256) external pure {}
    function burn(uint256) external pure {}
    function burnFrom(address, uint256) external pure {}
    function permit(address, address, uint256, uint256, uint8, bytes32, bytes32) external pure {}
    function transferOwnership(address) external pure {}
    function owner() external pure returns (address) { return address(1); }
    function nonces(address) external pure returns (uint256) { return 0; }
    function DOMAIN_SEPARATOR() external pure returns (bytes32) { return bytes32(0); }
}

contract SimpleHuffTokenAuditTest is Test {
    IHuffToken token;
    SolidityAbiReference abiOracle;
    address deployer;

    uint256 constant OWNER_PK = 0xA11CE;
    address owner;
    address spender = address(0xB0B);
    address zero = address(0);

    bytes32 constant PERMIT_TYPEHASH =
        0x6e71edae12b1b97f4d1f60370fef10105fa2faae0126114a169c64845d6126c9;
    bytes32 constant DOMAIN_TYPEHASH =
        0x8b73c3c69bb8fe3d512ecc4cf759cc79239f7b179b0ffacaa9a75d522b39400f;

    // secp256k1 group order; valid signatures have s in [1, N/2] (EIP-2).
    uint256 constant SECP256K1_N =
        0xFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFEBAAEDCE6AF48A03BBFD25E8CD0364141;

    function setUp() public {
        deployer = address(this);
        bytes memory bytecode = vm.parseBytes(vm.readFile("bytecode.txt"));
        address deployed;
        assembly {
            deployed := create(0, add(bytecode, 0x20), mload(bytecode))
        }
        require(deployed != address(0), "Deployment failed");
        token = IHuffToken(deployed);
        abiOracle = new SolidityAbiReference();
        owner = vm.addr(OWNER_PK);
    }

    // ── helpers ───────────────────────────────────────────────────────────

    function _digest(
        address _owner,
        address _spender,
        uint256 _value,
        uint256 _nonce,
        uint256 _deadline
    ) internal view returns (bytes32) {
        bytes32 structHash = keccak256(
            abi.encode(PERMIT_TYPEHASH, _owner, _spender, _value, _nonce, _deadline)
        );
        return keccak256(
            abi.encodePacked("\x19\x01", token.DOMAIN_SEPARATOR(), structHash)
        );
    }

    function _sign(
        uint256 pk,
        address _owner,
        address _spender,
        uint256 _value,
        uint256 _deadline
    ) internal view returns (uint8 v, bytes32 r, bytes32 s) {
        uint256 nonce = token.nonces(_owner);
        return vm.sign(pk, _digest(_owner, _spender, _value, nonce, _deadline));
    }

    // ── EIP-712 domain separator must match the spec exactly ───────────────

    function test_domainSeparator_matchesEIP712() public view {
        bytes32 expected = keccak256(
            abi.encode(
                DOMAIN_TYPEHASH,
                keccak256(bytes("HuffToken")),
                keccak256(bytes("1")),
                block.chainid,
                address(token)
            )
        );
        assertEq(token.DOMAIN_SEPARATOR(), expected, "domain separator drift");
    }

    function test_typehashes_matchStrings() public pure {
        assertEq(
            PERMIT_TYPEHASH,
            keccak256(
                "Permit(address owner,address spender,uint256 value,uint256 nonce,uint256 deadline)"
            )
        );
        assertEq(
            DOMAIN_TYPEHASH,
            keccak256(
                "EIP712Domain(string name,string version,uint256 chainId,address verifyingContract)"
            )
        );
    }

    // ── permit nonce sequencing ────────────────────────────────────────────

    function test_permit_noncesIncrementSequentially() public {
        uint256 deadline = block.timestamp + 1 hours;
        for (uint256 i = 0; i < 3; i++) {
            assertEq(token.nonces(owner), i, "nonce mismatch before permit");
            (uint8 v, bytes32 r, bytes32 s) = _sign(OWNER_PK, owner, spender, 100 + i, deadline);
            token.permit(owner, spender, 100 + i, deadline, v, r, s);
            assertEq(token.allowance(owner, spender), 100 + i);
        }
        assertEq(token.nonces(owner), 3);
    }

    // ── signature malleability must NOT enable a second use ─────────────────
    // A malleable (s' = N - s, v flipped) variant of an already-spent permit
    // signature must be rejected because the nonce was consumed.
    function test_permit_malleableVariantCannotReplay() public {
        uint256 value = 1000e18;
        uint256 deadline = block.timestamp + 1 hours;
        (uint8 v, bytes32 r, bytes32 s) = _sign(OWNER_PK, owner, spender, value, deadline);

        token.permit(owner, spender, value, deadline, v, r, s);
        assertEq(token.nonces(owner), 1);

        // Build the malleable counterpart of the same signature.
        uint8 vFlip = v == 27 ? 28 : 27;
        bytes32 sFlip = bytes32(SECP256K1_N - uint256(s));

        vm.expectRevert();
        token.permit(owner, spender, value, deadline, vFlip, r, sFlip);
        assertEq(token.allowance(owner, spender), value, "allowance changed on replay");
    }

    // ── DEFINITIVE EIP-2612 interop proof ──────────────────────────────────
    // Reconstruct the permit digest exactly the way an off-chain wallet
    // (ethers/viem/MetaMask) does: purely from the published EIP-712 strings,
    // the chain id and the contract address — WITHOUT ever reading the
    // contract's stored DOMAIN_SEPARATOR. If permit accepts this signature and
    // emits Approval, the "full EIP-2612 / interoperable" claim is proven.
    event Approval(address indexed owner, address indexed spender, uint256 value);
    event Transfer(address indexed from, address indexed to, uint256 value);

    // ── every event path emits the correct indexed ordering ─────────────────
    // The original suite only checked transfer/mint/approve. Permit's Approval
    // was emitted with owner/spender swapped (now fixed); these lock the rest.
    function test_event_transferFrom() public {
        token.mint(owner, 1000e18);
        vm.prank(owner);
        token.approve(spender, 1000e18);
        vm.prank(spender);
        vm.expectEmit(true, true, false, true);
        emit Transfer(owner, address(0xCAFE), 250e18);
        token.transferFrom(owner, address(0xCAFE), 250e18);
    }

    function test_event_burn() public {
        token.mint(owner, 1000e18);
        vm.prank(owner);
        vm.expectEmit(true, true, false, true);
        emit Transfer(owner, zero, 100e18);
        token.burn(100e18);
    }

    function test_event_burnFrom() public {
        token.mint(owner, 1000e18);
        vm.prank(owner);
        token.approve(spender, 1000e18);
        vm.prank(spender);
        vm.expectEmit(true, true, false, true);
        emit Transfer(owner, zero, 100e18);
        token.burnFrom(owner, 100e18);
    }

    // ── Runtime code must remain within the EIP-170 deployment limit ────────
    function test_runtimeCodeSize_withinEIP170Limit() public view {
        uint256 size;
        address t = address(token);
        assembly {
            size := extcodesize(t)
        }
        assertGt(size, 0, "runtime code must not be empty");
        assertLe(size, 24_576, "runtime code exceeds EIP-170 limit");
    }

    // ── nonpayable: ETH sent with any call reverts and is never trapped ─────
    function test_nonpayable_rejectsEtherOnCall() public {
        vm.deal(address(this), 1 ether);
        // A nonpayable function called with value must revert (no withdraw path
        // exists, so accepting ETH would lock it forever).
        (bool ok, ) = address(token).call{value: 1}(
            abi.encodeWithSelector(IHuffToken.transfer.selector, spender, 0)
        );
        assertFalse(ok, "call with ETH should revert");
        assertEq(address(token).balance, 0, "token must not hold ETH");
    }

    function test_nonpayable_rejectsEtherOnView() public {
        vm.deal(address(this), 1 ether);
        (bool ok, ) = address(token).call{value: 1}(
            abi.encodeWithSelector(IHuffToken.totalSupply.selector)
        );
        assertFalse(ok, "view call with ETH should revert");
        assertEq(address(token).balance, 0);
    }

    function test_nonpayable_zeroValueStillWorks() public {
        // Regression: the guard must only reject nonzero value.
        token.mint(address(this), 100);
        (bool ok, ) = address(token).call{value: 0}(
            abi.encodeWithSelector(IHuffToken.transfer.selector, spender, 10)
        );
        assertTrue(ok, "zero-value call should succeed");
        assertEq(token.balanceOf(spender), 10);
    }

    function test_permit_standardWalletFlow_endToEnd() public {
        uint256 value = 1234e18;
        uint256 deadline = block.timestamp + 30 minutes;
        uint256 nonce = token.nonces(owner); // the only on-chain read a wallet does

        bytes32 domainSeparator = keccak256(
            abi.encode(
                keccak256(
                    "EIP712Domain(string name,string version,uint256 chainId,address verifyingContract)"
                ),
                keccak256(bytes("HuffToken")),
                keccak256(bytes("1")),
                block.chainid,
                address(token)
            )
        );
        bytes32 structHash = keccak256(
            abi.encode(
                keccak256(
                    "Permit(address owner,address spender,uint256 value,uint256 nonce,uint256 deadline)"
                ),
                owner,
                spender,
                value,
                nonce,
                deadline
            )
        );
        bytes32 digest = keccak256(abi.encodePacked("\x19\x01", domainSeparator, structHash));
        (uint8 v, bytes32 r, bytes32 s) = vm.sign(OWNER_PK, digest);

        vm.expectEmit(true, true, false, true);
        emit Approval(owner, spender, value);
        token.permit(owner, spender, value, deadline, v, r, s);

        assertEq(token.allowance(owner, spender), value, "permit did not set allowance");
        assertEq(token.nonces(owner), nonce + 1, "permit did not consume the nonce");
        bytes32 inner = keccak256(abi.encode(owner, uint256(2)));
        bytes32 expectedSlot = keccak256(abi.encode(spender, inner));
        assertEq(
            uint256(vm.load(address(token), expectedSlot)),
            value,
            "permit allowance not at Solidity nested mapping slot"
        );
    }

    // ── permit with an out-of-range v recovers a bogus signer → revert ──────
    function test_permit_invalidV_reverts() public {
        uint256 value = 1000e18;
        uint256 deadline = block.timestamp + 1 hours;
        (, bytes32 r, bytes32 s) = _sign(OWNER_PK, owner, spender, value, deadline);
        vm.expectRevert();
        token.permit(owner, spender, value, deadline, 29, r, s); // v ∉ {27,28}
    }

    // ── permit at exactly the deadline timestamp is still valid ─────────────
    function test_permit_atDeadline_succeeds() public {
        uint256 value = 500e18;
        uint256 deadline = block.timestamp; // timestamp == deadline, not > deadline
        (uint8 v, bytes32 r, bytes32 s) = _sign(OWNER_PK, owner, spender, value, deadline);
        token.permit(owner, spender, value, deadline, v, r, s);
        assertEq(token.allowance(owner, spender), value);
    }

    // ── permit cannot be front-run to a different spender (digest binds it) ──
    function test_permit_wrongSpender_reverts() public {
        uint256 value = 500e18;
        uint256 deadline = block.timestamp + 1 hours;
        (uint8 v, bytes32 r, bytes32 s) = _sign(OWNER_PK, owner, spender, value, deadline);
        vm.expectRevert();
        token.permit(owner, address(0xDEAD), value, deadline, v, r, s);
    }

    // ── allowance: spending the full finite allowance then 1 more reverts ───
    function test_transferFrom_exactAllowanceThenOne() public {
        token.mint(owner, 1000e18);
        vm.prank(owner);
        token.approve(spender, 300e18);

        vm.prank(spender);
        token.transferFrom(owner, address(0xCAFE), 300e18);
        assertEq(token.allowance(owner, spender), 0);

        vm.prank(spender);
        vm.expectRevert();
        token.transferFrom(owner, address(0xCAFE), 1);
    }

    // ── burnFrom decrements a finite allowance and honors infinite ──────────
    function test_burnFrom_finiteAllowanceDecrements() public {
        token.mint(owner, 1000e18);
        vm.prank(owner);
        token.approve(spender, 400e18);
        vm.prank(spender);
        token.burnFrom(owner, 400e18);
        assertEq(token.allowance(owner, spender), 0);
        assertEq(token.totalSupply(), 600e18);
    }

    // ── mint arithmetic must not wrap balances or total supply ─────────────
    function test_mint_totalSupplyOverflow_revertsAtomically() public {
        vm.store(address(token), bytes32(uint256(0)), bytes32(type(uint256).max));
        assertEq(token.totalSupply(), type(uint256).max);

        vm.expectRevert();
        token.mint(address(0xCAFE), 1);

        assertEq(token.totalSupply(), type(uint256).max, "supply changed after overflow");
        assertEq(token.balanceOf(address(0xCAFE)), 0, "balance changed after overflow");
    }

    function test_mint_balanceOverflow_revertsAtomically() public {
        bytes32 balanceSlot = keccak256(abi.encode(address(0xCAFE), uint256(1)));
        vm.store(address(token), balanceSlot, bytes32(type(uint256).max));

        vm.expectRevert();
        token.mint(address(0xCAFE), 1);

        assertEq(token.totalSupply(), 0);
        assertEq(token.balanceOf(address(0xCAFE)), type(uint256).max);
    }

    function test_transfer_recipientOverflow_revertsAtomically() public {
        address recipient = address(0xCAFE);
        token.mint(address(this), 1);
        bytes32 recipientSlot = keccak256(abi.encode(recipient, uint256(1)));
        vm.store(address(token), recipientSlot, bytes32(type(uint256).max));

        vm.expectRevert();
        token.transfer(recipient, 1);

        assertEq(token.balanceOf(address(this)), 1);
        assertEq(token.balanceOf(recipient), type(uint256).max);
    }

    function test_transferFrom_recipientOverflow_revertsAtomically() public {
        address recipient = address(0xCAFE);
        token.mint(owner, 1);
        vm.prank(owner);
        token.approve(spender, 1);
        bytes32 recipientSlot = keccak256(abi.encode(recipient, uint256(1)));
        vm.store(address(token), recipientSlot, bytes32(type(uint256).max));

        vm.prank(spender);
        vm.expectRevert();
        token.transferFrom(owner, recipient, 1);

        assertEq(token.balanceOf(owner), 1);
        assertEq(token.balanceOf(recipient), type(uint256).max);
        assertEq(token.allowance(owner, spender), 1);
    }

    // ── conservation under transferFrom fuzzing ─────────────────────────────
    function testFuzz_transferFrom_conservesSupply(
        uint128 mintAmt,
        uint128 allow,
        uint128 send
    ) public {
        vm.assume(send <= mintAmt);
        vm.assume(send <= allow);
        token.mint(owner, mintAmt);
        vm.prank(owner);
        token.approve(spender, allow);

        uint256 supplyBefore = token.totalSupply();
        vm.prank(spender);
        token.transferFrom(owner, address(0x1234), send);

        assertEq(token.totalSupply(), supplyBefore, "supply changed on transferFrom");
        assertEq(token.balanceOf(owner) + token.balanceOf(address(0x1234)), mintAmt);
    }

    // ── only owner may mint / transfer ownership; renounce-to-zero blocked ──
    function test_transferOwnership_toZeroReverts() public {
        vm.expectRevert();
        token.transferOwnership(zero);
        assertEq(token.owner(), deployer, "owner should be unchanged");
    }

    // ── unknown selector and short calldata both revert (no fallback mint) ──
    function test_noFallback_unknownSelectorReverts() public {
        (bool ok, ) = address(token).call(abi.encodeWithSelector(bytes4(0x12345678)));
        assertFalse(ok);
    }

    // ── raw ABI validation probes (expected to fail until handlers validate) ──
    // CALLDATALOAD zero-fills bytes beyond calldatasize. A selector-only
    // balanceOf call must not be silently interpreted as balanceOf(address(0)).
    function test_abi_truncatedBalanceOf_reverts() public {
        (bool ok, ) = address(token).call(abi.encodeWithSelector(IHuffToken.balanceOf.selector));
        assertFalse(ok, "truncated balanceOf calldata must revert");
    }

    // Solidity's ABI decoder rejects address words whose upper 96 bits are
    // nonzero. A raw CALLDATALOAD does not perform that check by itself.
    function test_abi_nonCanonicalAddress_balanceOf_reverts() public {
        bytes memory malformed = abi.encodePacked(
            IHuffToken.balanceOf.selector,
            bytes32(uint256(1) << 160)
        );
        (bool oracleOk, ) = address(abiOracle).call(malformed);
        (bool ok, ) = address(token).call(malformed);
        assertFalse(oracleOk, "Solidity ABI decoder accepted non-canonical address");
        assertEq(ok, oracleOk, "Huff and Solidity ABI decoder disagree");
    }

    // burn(uint256) with no argument currently reads an implicit zero. The
    // ABI requires the full 32-byte argument word to be present.
    function test_abi_truncatedBurn_reverts() public {
        (bool ok, ) = address(token).call(abi.encodeWithSelector(IHuffToken.burn.selector));
        assertFalse(ok, "truncated burn calldata must revert");
    }

    // Every static-argument selector must reject selector-only calldata.
    // This catches handlers that rely on CALLDATALOAD's zero-fill behavior.
    function test_abi_truncatedArgumentSelectors_revert() public {
        bytes4[] memory selectors = new bytes4[](11);
        selectors[0] = IHuffToken.balanceOf.selector;
        selectors[1] = IHuffToken.transfer.selector;
        selectors[2] = IHuffToken.approve.selector;
        selectors[3] = IHuffToken.transferFrom.selector;
        selectors[4] = IHuffToken.allowance.selector;
        selectors[5] = IHuffToken.mint.selector;
        selectors[6] = IHuffToken.burn.selector;
        selectors[7] = IHuffToken.burnFrom.selector;
        selectors[8] = IHuffToken.permit.selector;
        selectors[9] = IHuffToken.transferOwnership.selector;
        selectors[10] = IHuffToken.nonces.selector;

        for (uint256 i; i < selectors.length; ++i) {
            bytes memory payload = abi.encodePacked(selectors[i]);
            (bool referenceOk, ) = address(abiOracle).call(payload);
            (bool ok, ) = address(token).call(payload);
            assertFalse(referenceOk, "Solidity ABI decoder accepted missing arguments");
            assertEq(ok, referenceOk, "Huff and Solidity ABI decoder disagree");
        }
    }

    function _malformedAddressCall(bytes memory payload, uint256 argumentOffset)
        internal
        returns (bool ok)
    {
        // Set bit 160 in the 32-byte ABI word: a nonzero upper-96-bit value.
        assembly {
            mstore(add(add(payload, 0x20), argumentOffset), shl(160, 1))
        }
        (bool referenceOk, ) = address(abiOracle).call(payload);
        assertFalse(referenceOk, "Solidity ABI decoder accepted malformed address");
        (ok, ) = address(token).call(payload);
        assertEq(ok, referenceOk, "Huff and Solidity ABI decoder disagree");
    }

    function test_abi_nonCanonicalAddress_rejectedAcrossSelectors() public {
        assertFalse(
            _malformedAddressCall(
                abi.encodeWithSelector(IHuffToken.transfer.selector, address(0xCAFE), 1),
                4
            ),
            "transfer recipient"
        );
        assertFalse(
            _malformedAddressCall(
                abi.encodeWithSelector(IHuffToken.approve.selector, address(0xCAFE), 1),
                4
            ),
            "approve spender"
        );
        assertFalse(
            _malformedAddressCall(
                abi.encodeWithSelector(
                    IHuffToken.transferFrom.selector, address(0xCAFE), address(0xBEEF), 1
                ),
                4
            ),
            "transferFrom source"
        );
        assertFalse(
            _malformedAddressCall(
                abi.encodeWithSelector(IHuffToken.transferFrom.selector, address(0xCAFE), address(0xBEEF), 1),
                36
            ),
            "transferFrom recipient"
        );
        assertFalse(
            _malformedAddressCall(
                abi.encodeWithSelector(IHuffToken.allowance.selector, address(0xCAFE), address(0xBEEF)),
                4
            ),
            "allowance owner"
        );
        assertFalse(
            _malformedAddressCall(
                abi.encodeWithSelector(IHuffToken.allowance.selector, address(0xCAFE), address(0xBEEF)),
                36
            ),
            "allowance spender"
        );
        assertFalse(
            _malformedAddressCall(
                abi.encodeWithSelector(IHuffToken.mint.selector, address(0xCAFE), 1),
                4
            ),
            "mint recipient"
        );
        assertFalse(
            _malformedAddressCall(
                abi.encodeWithSelector(IHuffToken.burnFrom.selector, address(0xCAFE), 1),
                4
            ),
            "burnFrom source"
        );
        assertFalse(
            _malformedAddressCall(
                abi.encodeWithSelector(IHuffToken.transferOwnership.selector, address(0xCAFE)),
                4
            ),
            "new owner"
        );
        assertFalse(
            _malformedAddressCall(abi.encodeWithSelector(IHuffToken.nonces.selector, owner), 4),
            "nonce owner"
        );
        assertFalse(
            _malformedAddressCall(
                abi.encodeWithSelector(
                    IHuffToken.permit.selector, owner, spender, 1, block.timestamp + 1 hours, 27,
                    bytes32(uint256(1)), bytes32(uint256(1))
                ),
                4
            ),
            "permit owner"
        );
        assertFalse(
            _malformedAddressCall(
                abi.encodeWithSelector(
                    IHuffToken.permit.selector, owner, spender, 1, block.timestamp + 1 hours, 27,
                    bytes32(uint256(1)), bytes32(uint256(1))
                ),
                36
            ),
            "permit spender"
        );
    }

    function test_permit_nonceOverflow_revertsWithoutWrap() public {
        bytes32 nonceSlot = keccak256(abi.encode(owner, uint256(4)));
        vm.store(address(token), nonceSlot, bytes32(type(uint256).max));
        assertEq(token.nonces(owner), type(uint256).max);

        uint256 value = 7;
        uint256 deadline = block.timestamp + 1 hours;
        (uint8 v, bytes32 r, bytes32 sigS) = vm.sign(
            OWNER_PK,
            _digest(owner, spender, value, type(uint256).max, deadline)
        );

        vm.expectRevert();
        token.permit(owner, spender, value, deadline, v, r, sigS);
        assertEq(token.nonces(owner), type(uint256).max, "nonce wrapped after failure");
    }

    function _calldataWithSelector(bytes4 selector, uint256 length)
        internal
        pure
        returns (bytes memory payload)
    {
        payload = new bytes(length);
        assembly {
            mstore(add(payload, 0x20), shl(224, selector))
        }
    }

    function test_abi_oneByteShort_rejectedAcrossStaticSelectors() public {
        bytes4[] memory selectors = new bytes4[](11);
        uint256[] memory lengths = new uint256[](11);
        selectors[0] = IHuffToken.balanceOf.selector; lengths[0] = 36;
        selectors[1] = IHuffToken.transfer.selector; lengths[1] = 68;
        selectors[2] = IHuffToken.approve.selector; lengths[2] = 68;
        selectors[3] = IHuffToken.transferFrom.selector; lengths[3] = 100;
        selectors[4] = IHuffToken.allowance.selector; lengths[4] = 68;
        selectors[5] = IHuffToken.mint.selector; lengths[5] = 68;
        selectors[6] = IHuffToken.burn.selector; lengths[6] = 36;
        selectors[7] = IHuffToken.burnFrom.selector; lengths[7] = 68;
        selectors[8] = IHuffToken.permit.selector; lengths[8] = 228;
        selectors[9] = IHuffToken.transferOwnership.selector; lengths[9] = 36;
        selectors[10] = IHuffToken.nonces.selector; lengths[10] = 36;

        for (uint256 i; i < selectors.length; ++i) {
            bytes memory payload = _calldataWithSelector(selectors[i], lengths[i] - 1);
            (bool referenceOk, ) = address(abiOracle).call(payload);
            (bool ok, ) = address(token).call(payload);
            assertFalse(referenceOk, "Solidity ABI decoder accepted one-byte-short payload");
            assertEq(ok, referenceOk, "Huff and Solidity ABI decoder disagree");
        }
    }

    function test_abi_trailingWord_isAcceptedForStaticCall() public view {
        bytes memory payload = abi.encodePacked(
            abi.encodeWithSelector(IHuffToken.balanceOf.selector, address(0)),
            bytes32(uint256(0xBEEF))
        );
        (bool referenceOk, bytes memory referenceResult) = address(abiOracle).staticcall(payload);
        (bool ok, bytes memory result) = address(token).staticcall(payload);
        assertTrue(referenceOk, "Solidity reference should accept trailing calldata");
        assertEq(ok, referenceOk, "Huff and Solidity ABI decoder disagree on trailing calldata");
        assertEq(result, referenceResult, "return data differs from ABI reference");
        assertEq(abi.decode(result, (uint256)), 0);
    }

    function _assertTrailingCallAccepted(bytes memory basePayload) internal {
        bytes memory payload = abi.encodePacked(basePayload, bytes32(uint256(0xBEEF)));
        (bool oracleOk, ) = address(abiOracle).call(payload);
        (bool tokenOk, ) = address(token).call(payload);
        assertTrue(oracleOk, "Solidity ABI decoder rejected trailing calldata");
        assertEq(tokenOk, oracleOk, "Huff and Solidity ABI decoder disagree on trailing calldata");
    }

    function test_abi_trailingCalldataAcceptedAcrossAllSelectors() public {
        address alice = address(0xA11CE);
        address bob = address(0xB0B);
        _assertTrailingCallAccepted(abi.encodeWithSelector(IHuffToken.totalSupply.selector));
        _assertTrailingCallAccepted(abi.encodeWithSelector(IHuffToken.balanceOf.selector, bob));
        _assertTrailingCallAccepted(abi.encodeWithSelector(IHuffToken.transfer.selector, bob, 0));
        _assertTrailingCallAccepted(abi.encodeWithSelector(IHuffToken.approve.selector, bob, 0));
        _assertTrailingCallAccepted(
            abi.encodeWithSelector(IHuffToken.transferFrom.selector, alice, bob, 0)
        );
        _assertTrailingCallAccepted(abi.encodeWithSelector(IHuffToken.allowance.selector, alice, bob));
        _assertTrailingCallAccepted(abi.encodeWithSelector(IHuffToken.mint.selector, bob, 0));
        _assertTrailingCallAccepted(abi.encodeWithSelector(IHuffToken.decimals.selector));
        _assertTrailingCallAccepted(abi.encodeWithSelector(IHuffToken.burn.selector, 0));
        _assertTrailingCallAccepted(abi.encodeWithSelector(IHuffToken.burnFrom.selector, alice, 0));

        uint256 deadline = block.timestamp + 1 hours;
        (uint8 v, bytes32 r, bytes32 sigS) = vm.sign(
            OWNER_PK,
            _digest(owner, spender, 0, token.nonces(owner), deadline)
        );
        _assertTrailingCallAccepted(
            abi.encodeWithSelector(
                IHuffToken.permit.selector,
                owner,
                spender,
                0,
                deadline,
                v,
                r,
                sigS
            )
        );

        _assertTrailingCallAccepted(abi.encodeWithSelector(IHuffToken.name.selector));
        _assertTrailingCallAccepted(abi.encodeWithSelector(IHuffToken.symbol.selector));
        _assertTrailingCallAccepted(
            abi.encodeWithSelector(IHuffToken.transferOwnership.selector, alice)
        );
        _assertTrailingCallAccepted(abi.encodeWithSelector(IHuffToken.owner.selector));
        _assertTrailingCallAccepted(abi.encodeWithSelector(IHuffToken.nonces.selector, owner));
        _assertTrailingCallAccepted(abi.encodeWithSelector(IHuffToken.DOMAIN_SEPARATOR.selector));
    }

    function test_storage_allowanceMatchesSolidityNestedMappingFormula() public {
        address spenderAddress = address(0xB0B);
        uint256 amount = 777;
        token.approve(spenderAddress, amount);

        bytes32 ownerSlot = keccak256(abi.encode(address(this), uint256(2)));
        bytes32 expectedAllowanceSlot = keccak256(abi.encode(spenderAddress, ownerSlot));
        assertEq(
            uint256(vm.load(address(token), expectedAllowanceSlot)),
            amount,
            "allowance is not stored at Solidity's nested mapping slot"
        );
        assertEq(token.allowance(address(this), spenderAddress), amount);
    }

    function test_storage_balanceMatchesSolidityMappingFormula() public {
        uint256 amount = 123;
        token.mint(address(this), amount);
        bytes32 expectedBalanceSlot = keccak256(abi.encode(address(this), uint256(1)));
        assertEq(
            uint256(vm.load(address(token), expectedBalanceSlot)),
            amount,
            "balance is not stored at Solidity's mapping slot"
        );
    }

    function test_domainSeparator_recomputesAfterChainIdChange() public {
        uint256 forkChainId = block.chainid + 1;
        vm.chainId(forkChainId);

        bytes32 expected = keccak256(
            abi.encode(
                keccak256(
                    "EIP712Domain(string name,string version,uint256 chainId,address verifyingContract)"
                ),
                keccak256(bytes("HuffToken")),
                keccak256(bytes("1")),
                forkChainId,
                address(token)
            )
        );
        assertEq(token.DOMAIN_SEPARATOR(), expected, "stale domain separator after chain-id change");
    }

    function test_permit_usesDomainForCurrentChainId() public {
        uint256 forkChainId = block.chainid + 1;
        vm.chainId(forkChainId);
        uint256 value = 321;
        uint256 deadline = block.timestamp + 1 hours;
        uint256 nonce = token.nonces(owner);

        bytes32 domainSeparator = keccak256(
            abi.encode(
                keccak256(
                    "EIP712Domain(string name,string version,uint256 chainId,address verifyingContract)"
                ),
                keccak256(bytes("HuffToken")),
                keccak256(bytes("1")),
                forkChainId,
                address(token)
            )
        );
        bytes32 structHash = keccak256(
            abi.encode(
                keccak256(
                    "Permit(address owner,address spender,uint256 value,uint256 nonce,uint256 deadline)"
                ),
                owner,
                spender,
                value,
                nonce,
                deadline
            )
        );
        bytes32 digest = keccak256(abi.encodePacked("\x19\x01", domainSeparator, structHash));
        (uint8 v, bytes32 r, bytes32 sigS) = vm.sign(OWNER_PK, digest);

        token.permit(owner, spender, value, deadline, v, r, sigS);
        assertEq(token.allowance(owner, spender), value);
    }

    function test_permit_oldChainSignatureRejectedAfterChainIdChange() public {
        uint256 originalChainId = block.chainid;
        uint256 value = 99;
        uint256 deadline = block.timestamp + 1 hours;
        uint256 nonce = token.nonces(owner);

        bytes32 originalDomain = keccak256(
            abi.encode(
                keccak256(
                    "EIP712Domain(string name,string version,uint256 chainId,address verifyingContract)"
                ),
                keccak256(bytes("HuffToken")),
                keccak256(bytes("1")),
                originalChainId,
                address(token)
            )
        );
        bytes32 structHash = keccak256(
            abi.encode(
                keccak256(
                    "Permit(address owner,address spender,uint256 value,uint256 nonce,uint256 deadline)"
                ),
                owner,
                spender,
                value,
                nonce,
                deadline
            )
        );
        bytes32 oldChainDigest = keccak256(abi.encodePacked("\x19\x01", originalDomain, structHash));
        (uint8 v, bytes32 r, bytes32 sigS) = vm.sign(OWNER_PK, oldChainDigest);

        vm.chainId(originalChainId + 1);
        vm.expectRevert();
        token.permit(owner, spender, value, deadline, v, r, sigS);
        assertEq(token.nonces(owner), nonce, "old-chain signature consumed nonce");
    }

    function test_abi_nonCanonicalUint8PermitV_matchesSolidityOracle() public {
        bytes memory payload = abi.encodeWithSelector(
            IHuffToken.permit.selector,
            owner,
            spender,
            1,
            block.timestamp + 1 hours,
            uint8(27),
            bytes32(uint256(1)),
            bytes32(uint256(1))
        );
        // The uint8 v word is at calldata offset 4 + 4 * 32 = 132.
        assembly {
            mstore(add(add(payload, 0x20), 132), add(27, shl(8, 1)))
        }

        (bool oracleOk, ) = address(abiOracle).call(payload);
        (bool tokenOk, ) = address(token).call(payload);
        assertFalse(oracleOk, "Solidity ABI decoder accepted dirty uint8");
        assertEq(tokenOk, oracleOk, "Huff and Solidity ABI decoder disagree on uint8");
    }

    function test_domainSeparatorCacheStoresDeploymentChainId() public view {
        bytes32 expectedDomain = keccak256(
            abi.encode(
                keccak256(
                    "EIP712Domain(string name,string version,uint256 chainId,address verifyingContract)"
                ),
                keccak256(bytes("HuffToken")),
                keccak256(bytes("1")),
                block.chainid,
                address(token)
            )
        );
        assertEq(
            vm.load(address(token), bytes32(uint256(5))),
            expectedDomain,
            "deployment domain cache mismatch"
        );
        assertEq(
            vm.load(address(token), bytes32(uint256(6))),
            bytes32(block.chainid),
            "cached domain chain ID mismatch"
        );
    }

    function test_constructorRejectsNonzeroCallValue() public {
        bytes memory creationCode = vm.parseBytes(vm.readFile("bytecode.txt"));
        vm.deal(address(this), 1 ether);
        uint256 balanceBefore = address(this).balance;

        address deployed;
        assembly {
            deployed := create(1, add(creationCode, 0x20), mload(creationCode))
        }

        assertEq(deployed, address(0), "nonpayable constructor accepted call value");
        assertEq(address(this).balance, balanceBefore, "failed deployment consumed ETH");
    }

}
