// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import "forge-std/Test.sol";
import {IHuffToken} from "./SimpleHuffToken.t.sol";
import {SolidityTokenReference} from "./SolidityTokenReference.sol";

/// @notice Differential tests compare observable behavior, not implementation details.
contract SimpleHuffTokenDifferentialTest is Test {
    IHuffToken internal huff;
    SolidityTokenReference internal referenceToken;

    address internal constant ALICE = address(0xA11CE);
    address internal constant BOB = address(0xB0B);
    uint256 internal constant PERMIT_PK = 0xA11CE;

    function setUp() public {
        string memory bytecodeHex = vm.readFile("bytecode.txt");
        bytes memory bytecode = vm.parseBytes(bytecodeHex);
        address deployed;
        assembly {
            deployed := create(0, add(bytecode, 0x20), mload(bytecode))
        }
        require(deployed != address(0), "Huff deployment failed");
        huff = IHuffToken(deployed);
        referenceToken = new SolidityTokenReference();

        assertEq(huff.owner(), referenceToken.owner(), "owner mismatch at deployment");
        assertEq(
            huff.DOMAIN_SEPARATOR(),
            _domainSeparator(address(huff), block.chainid),
            "Huff domain mismatch"
        );
        assertEq(
            referenceToken.DOMAIN_SEPARATOR(),
            _domainSeparator(address(referenceToken), block.chainid),
            "Solidity reference domain mismatch"
        );
    }

    function testFuzz_approveParity(uint96 amount) public {
        bytes memory callData = abi.encodeWithSelector(IHuffToken.approve.selector, BOB, amount);
        _assertCallAndLogsEqual(callData, callData);
        assertEq(huff.allowance(address(this), BOB), referenceToken.allowance(address(this), BOB));
    }

    function testFuzz_mintParity(uint96 amount, address recipient) public {
        vm.assume(recipient != address(0));
        bytes memory callData = abi.encodeWithSelector(IHuffToken.mint.selector, recipient, amount);
        _assertCallAndLogsEqual(callData, callData);
        assertEq(huff.totalSupply(), referenceToken.totalSupply(), "mint supply mismatch");
        assertEq(huff.balanceOf(recipient), referenceToken.balanceOf(recipient), "mint balance mismatch");
    }

    function testFuzz_burnParity(uint96 minted, uint96 burned) public {
        vm.assume(burned <= minted);
        huff.mint(address(this), minted);
        referenceToken.mint(address(this), minted);

        bytes memory callData = abi.encodeWithSelector(IHuffToken.burn.selector, burned);
        _assertCallAndLogsEqual(callData, callData);
        assertEq(huff.totalSupply(), referenceToken.totalSupply(), "burn supply mismatch");
        assertEq(
            huff.balanceOf(address(this)),
            referenceToken.balanceOf(address(this)),
            "burn balance mismatch"
        );
    }

    function testFuzz_transferParity(
        uint96 minted,
        uint96 amount,
        address recipient
    ) public {
        vm.assume(recipient != address(0));
        vm.assume(amount <= minted);

        huff.mint(address(this), minted);
        referenceToken.mint(address(this), minted);

        bytes memory callData = abi.encodeWithSelector(IHuffToken.transfer.selector, recipient, amount);
        vm.recordLogs();
        (bool huffOk, bytes memory huffReturn) = address(huff).call(callData);
        Vm.Log[] memory huffLogs = vm.getRecordedLogs();

        vm.recordLogs();
        (bool referenceTokenOk, bytes memory referenceTokenReturn) = address(referenceToken).call(callData);
        Vm.Log[] memory referenceTokenLogs = vm.getRecordedLogs();

        assertEq(huffOk, referenceTokenOk, "transfer success mismatch");
        assertEq(huffReturn, referenceTokenReturn, "transfer return data mismatch");
        _assertLogsEqual(huffLogs, referenceTokenLogs);

        assertEq(huff.totalSupply(), referenceToken.totalSupply(), "supply mismatch");
        assertEq(huff.balanceOf(address(this)), referenceToken.balanceOf(address(this)), "sender balance mismatch");
        assertEq(huff.balanceOf(recipient), referenceToken.balanceOf(recipient), "recipient balance mismatch");
    }

    function testFuzz_transferFromAllowanceParity(
        uint96 minted,
        uint96 approved,
        uint96 spent
    ) public {
        vm.assume(approved <= minted);
        vm.assume(spent <= approved);

        huff.mint(ALICE, minted);
        referenceToken.mint(ALICE, minted);

        bytes memory approveData = abi.encodeWithSelector(IHuffToken.approve.selector, address(this), approved);
        vm.prank(ALICE);
        (bool huffApproveOk, bytes memory huffApproveReturn) = address(huff).call(approveData);
        vm.prank(ALICE);
        (bool refApproveOk, bytes memory refApproveReturn) = address(referenceToken).call(approveData);
        assertEq(huffApproveOk, refApproveOk, "approve success mismatch");
        assertEq(huffApproveReturn, refApproveReturn, "approve return mismatch");

        bytes memory spendData = abi.encodeWithSelector(
            IHuffToken.transferFrom.selector,
            ALICE,
            BOB,
            spent
        );
        vm.recordLogs();
        (bool huffOk, bytes memory huffReturn) = address(huff).call(spendData);
        Vm.Log[] memory huffLogs = vm.getRecordedLogs();

        vm.recordLogs();
        (bool referenceTokenOk, bytes memory referenceTokenReturn) = address(referenceToken).call(spendData);
        Vm.Log[] memory referenceTokenLogs = vm.getRecordedLogs();

        assertEq(huffOk, referenceTokenOk, "transferFrom success mismatch");
        assertEq(huffReturn, referenceTokenReturn, "transferFrom return mismatch");
        _assertLogsEqual(huffLogs, referenceTokenLogs);

        assertEq(huff.totalSupply(), referenceToken.totalSupply(), "supply mismatch");
        assertEq(huff.balanceOf(ALICE), referenceToken.balanceOf(ALICE), "source balance mismatch");
        assertEq(huff.balanceOf(BOB), referenceToken.balanceOf(BOB), "recipient balance mismatch");
        assertEq(huff.allowance(ALICE, address(this)), referenceToken.allowance(ALICE, address(this)), "allowance mismatch");
    }

    function testFuzz_burnFromParity(uint96 minted, uint96 burned) public {
        vm.assume(burned <= minted);
        huff.mint(ALICE, minted);
        referenceToken.mint(ALICE, minted);

        bytes memory approveData = abi.encodeWithSelector(IHuffToken.approve.selector, address(this), burned);
        vm.prank(ALICE);
        address(huff).call(approveData);
        vm.prank(ALICE);
        address(referenceToken).call(approveData);

        bytes memory burnData = abi.encodeWithSelector(IHuffToken.burnFrom.selector, ALICE, burned);
        vm.recordLogs();
        (bool huffOk, ) = address(huff).call(burnData);
        Vm.Log[] memory huffLogs = vm.getRecordedLogs();

        vm.recordLogs();
        (bool referenceTokenOk, ) = address(referenceToken).call(burnData);
        Vm.Log[] memory referenceTokenLogs = vm.getRecordedLogs();

        assertEq(huffOk, referenceTokenOk, "burnFrom success mismatch");
        _assertLogsEqual(huffLogs, referenceTokenLogs);
        assertEq(huff.totalSupply(), referenceToken.totalSupply(), "supply mismatch");
        assertEq(huff.balanceOf(ALICE), referenceToken.balanceOf(ALICE), "balance mismatch");
        assertEq(huff.allowance(ALICE, address(this)), referenceToken.allowance(ALICE, address(this)), "allowance mismatch");
    }

    function _assertCallFailsAndLogsMatch(bytes memory callData, address callerAddress) internal {
        vm.recordLogs();
        vm.prank(callerAddress);
        (bool huffOk, ) = address(huff).call(callData);
        Vm.Log[] memory huffLogs = vm.getRecordedLogs();

        vm.recordLogs();
        vm.prank(callerAddress);
        (bool referenceOk, ) = address(referenceToken).call(callData);
        Vm.Log[] memory referenceLogs = vm.getRecordedLogs();

        assertFalse(huffOk, "Huff call unexpectedly succeeded");
        assertEq(huffOk, referenceOk, "revert behavior mismatch");
        _assertLogsEqual(huffLogs, referenceLogs);
    }

    function test_boundaryParity_maxUintExactRecipientCredit() public {
        uint256 nearMax = type(uint256).max - 1;
        huff.mint(ALICE, nearMax);
        referenceToken.mint(ALICE, nearMax);
        huff.mint(BOB, 1);
        referenceToken.mint(BOB, 1);

        bytes memory approveData = abi.encodeWithSelector(
            IHuffToken.approve.selector,
            address(this),
            nearMax
        );
        vm.prank(ALICE);
        (bool huffApproveOk, bytes memory huffApproveReturn) = address(huff).call(approveData);
        vm.prank(ALICE);
        (bool referenceApproveOk, bytes memory referenceApproveReturn) = address(referenceToken).call(approveData);
        assertTrue(huffApproveOk && referenceApproveOk, "near-max approval failed");
        assertEq(huffApproveReturn, referenceApproveReturn, "near-max approval return mismatch");

        bytes memory spendData = abi.encodeWithSelector(
            IHuffToken.transferFrom.selector,
            ALICE,
            BOB,
            nearMax
        );
        _assertCallAndLogsEqual(spendData, spendData);

        assertEq(huff.totalSupply(), type(uint256).max, "supply did not reach exact max");
        assertEq(huff.totalSupply(), referenceToken.totalSupply(), "exact-max supply mismatch");
        assertEq(huff.balanceOf(ALICE), 0, "near-max source not fully debited");
        assertEq(huff.balanceOf(ALICE), referenceToken.balanceOf(ALICE), "near-max source mismatch");
        assertEq(huff.balanceOf(BOB), type(uint256).max, "recipient did not reach exact max");
        assertEq(huff.balanceOf(BOB), referenceToken.balanceOf(BOB), "exact-max recipient mismatch");
        assertEq(huff.allowance(ALICE, address(this)), 0, "finite allowance not fully consumed");
        assertEq(
            huff.allowance(ALICE, address(this)),
            referenceToken.allowance(ALICE, address(this)),
            "near-max allowance mismatch"
        );
    }

    function test_boundaryParity_zeroAmountOperations() public {
        bytes memory mintData = abi.encodeWithSelector(IHuffToken.mint.selector, BOB, 0);
        _assertCallAndLogsEqual(mintData, mintData);

        bytes memory transferData = abi.encodeWithSelector(IHuffToken.transfer.selector, BOB, 0);
        _assertCallAndLogsEqual(transferData, transferData);

        bytes memory approveData = abi.encodeWithSelector(IHuffToken.approve.selector, BOB, 0);
        _assertCallAndLogsEqual(approveData, approveData);

        bytes memory transferFromData = abi.encodeWithSelector(
            IHuffToken.transferFrom.selector,
            ALICE,
            BOB,
            0
        );
        _assertCallAndLogsEqual(transferFromData, transferFromData);

        bytes memory burnData = abi.encodeWithSelector(IHuffToken.burn.selector, 0);
        _assertCallAndLogsEqual(burnData, burnData);

        bytes memory burnFromData = abi.encodeWithSelector(IHuffToken.burnFrom.selector, ALICE, 0);
        _assertCallAndLogsEqual(burnFromData, burnFromData);

        assertEq(huff.totalSupply(), 0, "zero operations changed Huff supply");
        assertEq(huff.totalSupply(), referenceToken.totalSupply(), "zero operations supply mismatch");
        assertEq(huff.balanceOf(BOB), referenceToken.balanceOf(BOB), "zero operations balance mismatch");
        assertEq(huff.allowance(address(this), BOB), referenceToken.allowance(address(this), BOB));
        assertEq(huff.allowance(ALICE, address(this)), referenceToken.allowance(ALICE, address(this)));
    }

    function test_boundaryParity_maxUintInfiniteAllowance() public {
        bytes memory mintData = abi.encodeWithSelector(
            IHuffToken.mint.selector,
            ALICE,
            type(uint256).max
        );
        _assertCallAndLogsEqual(mintData, mintData);

        bytes memory approveData = abi.encodeWithSelector(
            IHuffToken.approve.selector,
            address(this),
            type(uint256).max
        );
        vm.recordLogs();
        vm.prank(ALICE);
        (bool huffApproveOk, bytes memory huffApproveReturn) = address(huff).call(approveData);
        Vm.Log[] memory huffApproveLogs = vm.getRecordedLogs();

        vm.recordLogs();
        vm.prank(ALICE);
        (bool referenceApproveOk, bytes memory referenceApproveReturn) = address(referenceToken).call(approveData);
        Vm.Log[] memory referenceApproveLogs = vm.getRecordedLogs();

        assertTrue(huffApproveOk && referenceApproveOk, "max allowance approval failed");
        assertEq(huffApproveReturn, referenceApproveReturn, "max approval return mismatch");
        _assertLogsEqual(huffApproveLogs, referenceApproveLogs);

        bytes memory spendData = abi.encodeWithSelector(
            IHuffToken.transferFrom.selector,
            ALICE,
            BOB,
            type(uint256).max
        );
        _assertCallAndLogsEqual(spendData, spendData);

        assertEq(huff.totalSupply(), type(uint256).max, "Huff max supply changed");
        assertEq(huff.totalSupply(), referenceToken.totalSupply(), "max supply mismatch");
        assertEq(huff.balanceOf(ALICE), 0, "Huff source not fully debited");
        assertEq(huff.balanceOf(ALICE), referenceToken.balanceOf(ALICE), "max source balance mismatch");
        assertEq(huff.balanceOf(BOB), type(uint256).max, "Huff recipient not fully credited");
        assertEq(huff.balanceOf(BOB), referenceToken.balanceOf(BOB), "max recipient balance mismatch");
        assertEq(
            huff.allowance(ALICE, address(this)),
            type(uint256).max,
            "infinite allowance was decremented"
        );
        assertEq(
            huff.allowance(ALICE, address(this)),
            referenceToken.allowance(ALICE, address(this)),
            "infinite allowance mismatch"
        );
    }

    function test_revertParity_insufficientTransferAndBurnPaths() public {
        _assertCallFailsAndLogsMatch(
            abi.encodeWithSelector(IHuffToken.transfer.selector, BOB, 1),
            address(this)
        );
        _assertCallFailsAndLogsMatch(
            abi.encodeWithSelector(IHuffToken.burn.selector, 1),
            address(this)
        );
        _assertCallFailsAndLogsMatch(
            abi.encodeWithSelector(IHuffToken.burnFrom.selector, ALICE, 1),
            address(this)
        );

        bytes memory approveData = abi.encodeWithSelector(
            IHuffToken.approve.selector,
            address(this),
            1
        );
        vm.prank(ALICE);
        (bool huffApproveOk, ) = address(huff).call(approveData);
        vm.prank(ALICE);
        (bool referenceApproveOk, ) = address(referenceToken).call(approveData);
        assertTrue(huffApproveOk && referenceApproveOk, "fixture approval failed");

        _assertCallFailsAndLogsMatch(
            abi.encodeWithSelector(IHuffToken.burnFrom.selector, ALICE, 1),
            address(this)
        );
        assertEq(huff.allowance(ALICE, address(this)), 1, "Huff burnFrom failure consumed allowance");
        assertEq(
            huff.allowance(ALICE, address(this)),
            referenceToken.allowance(ALICE, address(this)),
            "burnFrom failure allowance mismatch"
        );
        assertEq(huff.balanceOf(ALICE), referenceToken.balanceOf(ALICE), "burnFrom failure changed balance");
        assertEq(huff.totalSupply(), referenceToken.totalSupply(), "burnFrom failure changed supply");
    }

    function test_revertParity_permitExpiredAndInvalidSignature() public {
        address permitOwner = vm.addr(PERMIT_PK);
        bytes memory expiredPermit = abi.encodeWithSelector(
            IHuffToken.permit.selector,
            permitOwner,
            BOB,
            1,
            block.timestamp - 1,
            uint8(27),
            bytes32(uint256(1)),
            bytes32(uint256(1))
        );
        _assertCallFailsAndLogsMatch(expiredPermit, address(this));

        bytes memory invalidSignature = abi.encodeWithSelector(
            IHuffToken.permit.selector,
            permitOwner,
            BOB,
            1,
            block.timestamp + 1 days,
            uint8(27),
            bytes32(uint256(1)),
            bytes32(uint256(1))
        );
        _assertCallFailsAndLogsMatch(invalidSignature, address(this));

        assertEq(huff.nonces(permitOwner), referenceToken.nonces(permitOwner), "failed permit changed nonce");
        assertEq(
            huff.allowance(permitOwner, BOB),
            referenceToken.allowance(permitOwner, BOB),
            "failed permit changed allowance"
        );
    }

    function test_revertParity_insufficientTransferFromAllowanceAndUnauthorizedOwnership() public {
        huff.mint(ALICE, 1);
        referenceToken.mint(ALICE, 1);

        _assertCallFailsAndLogsMatch(
            abi.encodeWithSelector(IHuffToken.transferFrom.selector, ALICE, BOB, 1),
            address(this)
        );
        _assertCallFailsAndLogsMatch(
            abi.encodeWithSelector(IHuffToken.transferOwnership.selector, BOB),
            ALICE
        );

        assertEq(huff.balanceOf(ALICE), referenceToken.balanceOf(ALICE), "failed calls changed Alice balance");
        assertEq(huff.balanceOf(BOB), referenceToken.balanceOf(BOB), "failed calls credited Bob");
        assertEq(huff.allowance(ALICE, address(this)), 0, "failed transferFrom changed allowance");
        assertEq(
            huff.allowance(ALICE, address(this)),
            referenceToken.allowance(ALICE, address(this)),
            "failed transferFrom allowance mismatch"
        );
        assertEq(huff.owner(), referenceToken.owner(), "unauthorized ownership call changed owner");
        assertEq(huff.totalSupply(), referenceToken.totalSupply(), "failed calls changed supply");
    }

    function test_revertParity_zeroAddressGuards() public {
        _assertCallFailsAndLogsMatch(
            abi.encodeWithSelector(IHuffToken.approve.selector, address(0), 1),
            address(this)
        );
        _assertCallFailsAndLogsMatch(
            abi.encodeWithSelector(IHuffToken.transfer.selector, address(0), 1),
            address(this)
        );
        _assertCallFailsAndLogsMatch(
            abi.encodeWithSelector(IHuffToken.transferFrom.selector, address(0), BOB, 1),
            address(this)
        );
        _assertCallFailsAndLogsMatch(
            abi.encodeWithSelector(IHuffToken.transferFrom.selector, ALICE, address(0), 1),
            address(this)
        );
        _assertCallFailsAndLogsMatch(
            abi.encodeWithSelector(IHuffToken.mint.selector, address(0), 1),
            address(this)
        );
        _assertCallFailsAndLogsMatch(
            abi.encodeWithSelector(IHuffToken.burnFrom.selector, address(0), 1),
            address(this)
        );
        _assertCallFailsAndLogsMatch(
            abi.encodeWithSelector(IHuffToken.transferOwnership.selector, address(0)),
            address(this)
        );
        _assertCallFailsAndLogsMatch(
            abi.encodeWithSelector(
                IHuffToken.permit.selector,
                address(0),
                BOB,
                1,
                block.timestamp + 1 days,
                uint8(27),
                bytes32(0),
                bytes32(0)
            ),
            address(this)
        );
        _assertCallFailsAndLogsMatch(
            abi.encodeWithSelector(
                IHuffToken.permit.selector,
                ALICE,
                address(0),
                1,
                block.timestamp + 1 days,
                uint8(27),
                bytes32(0),
                bytes32(0)
            ),
            address(this)
        );

        assertEq(huff.totalSupply(), referenceToken.totalSupply(), "zero-address failures changed supply");
        assertEq(huff.owner(), referenceToken.owner(), "zero-address failures changed owner");
        assertEq(huff.balanceOf(ALICE), referenceToken.balanceOf(ALICE), "zero-address failures changed Alice");
        assertEq(huff.balanceOf(BOB), referenceToken.balanceOf(BOB), "zero-address failures changed Bob");
    }

    function test_revertParity_unauthorizedMint() public {
        bytes memory callData = abi.encodeWithSelector(IHuffToken.mint.selector, BOB, 1);
        _assertCallFailsAndLogsMatch(callData, ALICE);
        assertEq(huff.totalSupply(), referenceToken.totalSupply(), "failed mint changed supply");
        assertEq(huff.balanceOf(BOB), referenceToken.balanceOf(BOB), "failed mint changed balance");
    }

    function test_revertParity_insufficientBalanceRestoresAllowance() public {
        huff.mint(ALICE, 1);
        referenceToken.mint(ALICE, 1);

        bytes memory approveData = abi.encodeWithSelector(
            IHuffToken.approve.selector,
            address(this),
            2
        );
        vm.prank(ALICE);
        address(huff).call(approveData);
        vm.prank(ALICE);
        address(referenceToken).call(approveData);

        bytes memory spendData = abi.encodeWithSelector(
            IHuffToken.transferFrom.selector,
            ALICE,
            BOB,
            2
        );
        _assertCallFailsAndLogsMatch(spendData, address(this));

        assertEq(huff.balanceOf(ALICE), referenceToken.balanceOf(ALICE), "failed spend changed balance");
        assertEq(huff.balanceOf(BOB), referenceToken.balanceOf(BOB), "failed spend credited recipient");
        assertEq(
            huff.allowance(ALICE, address(this)),
            referenceToken.allowance(ALICE, address(this)),
            "failed spend did not roll back allowance"
        );
        assertEq(huff.allowance(ALICE, address(this)), 2, "allowance was consumed on revert");
        assertEq(huff.totalSupply(), referenceToken.totalSupply(), "failed spend changed supply");
    }

    function test_revertParity_mintRecipientBalanceOverflow() public {
        bytes32 recipientSlot = keccak256(abi.encode(BOB, uint256(1)));
        vm.store(address(huff), recipientSlot, bytes32(type(uint256).max));
        vm.store(address(referenceToken), recipientSlot, bytes32(type(uint256).max));

        bytes memory callData = abi.encodeWithSelector(IHuffToken.mint.selector, BOB, 1);
        _assertCallFailsAndLogsMatch(callData, address(this));
        assertEq(huff.totalSupply(), referenceToken.totalSupply(), "failed mint changed supply");
        assertEq(huff.balanceOf(BOB), referenceToken.balanceOf(BOB), "failed mint changed recipient");
        assertEq(huff.balanceOf(BOB), type(uint256).max, "recipient fixture was not preserved");
    }

    function test_revertParity_mintTotalSupplyOverflow() public {
        vm.store(address(huff), bytes32(uint256(0)), bytes32(type(uint256).max));
        vm.store(address(referenceToken), bytes32(uint256(0)), bytes32(type(uint256).max));

        bytes memory callData = abi.encodeWithSelector(IHuffToken.mint.selector, BOB, 1);
        _assertCallFailsAndLogsMatch(callData, address(this));
        assertEq(huff.totalSupply(), referenceToken.totalSupply(), "failed mint changed supply");
        assertEq(huff.totalSupply(), type(uint256).max, "supply fixture was not preserved");
        assertEq(huff.balanceOf(BOB), referenceToken.balanceOf(BOB), "failed mint changed recipient");
    }

    function test_revertParity_transferRecipientBalanceOverflow() public {
        huff.mint(address(this), 1);
        referenceToken.mint(address(this), 1);
        bytes32 recipientSlot = keccak256(abi.encode(BOB, uint256(1)));
        vm.store(address(huff), recipientSlot, bytes32(type(uint256).max));
        vm.store(address(referenceToken), recipientSlot, bytes32(type(uint256).max));

        bytes memory callData = abi.encodeWithSelector(IHuffToken.transfer.selector, BOB, 1);
        _assertCallFailsAndLogsMatch(callData, address(this));
        assertEq(huff.balanceOf(address(this)), referenceToken.balanceOf(address(this)));
        assertEq(huff.balanceOf(BOB), referenceToken.balanceOf(BOB));
        assertEq(huff.totalSupply(), referenceToken.totalSupply());
        assertEq(huff.balanceOf(address(this)), 1, "sender debit was not rolled back");
    }

    function test_revertParity_transferFromRecipientOverflow() public {
        huff.mint(ALICE, 1);
        referenceToken.mint(ALICE, 1);

        bytes memory approveData = abi.encodeWithSelector(
            IHuffToken.approve.selector,
            address(this),
            1
        );
        vm.prank(ALICE);
        address(huff).call(approveData);
        vm.prank(ALICE);
        address(referenceToken).call(approveData);

        bytes32 recipientSlot = keccak256(abi.encode(BOB, uint256(1)));
        vm.store(address(huff), recipientSlot, bytes32(type(uint256).max));
        vm.store(address(referenceToken), recipientSlot, bytes32(type(uint256).max));

        bytes memory callData = abi.encodeWithSelector(
            IHuffToken.transferFrom.selector,
            ALICE,
            BOB,
            1
        );
        _assertCallFailsAndLogsMatch(callData, address(this));
        assertEq(huff.balanceOf(ALICE), referenceToken.balanceOf(ALICE));
        assertEq(huff.balanceOf(BOB), referenceToken.balanceOf(BOB));
        assertEq(
            huff.allowance(ALICE, address(this)),
            referenceToken.allowance(ALICE, address(this))
        );
        assertEq(huff.balanceOf(ALICE), 1, "source debit was not rolled back");
        assertEq(huff.allowance(ALICE, address(this)), 1, "allowance decrement was not rolled back");
        assertEq(huff.totalSupply(), referenceToken.totalSupply());
    }

    function test_revertParity_permitNonceOverflow() public {
        address permitOwner = vm.addr(PERMIT_PK);
        bytes32 nonceSlot = keccak256(abi.encode(permitOwner, uint256(4)));
        vm.store(address(huff), nonceSlot, bytes32(type(uint256).max));
        vm.store(address(referenceToken), nonceSlot, bytes32(type(uint256).max));

        bytes memory huffPermitData = _buildPermitCallData(permitOwner, address(huff));
        bytes memory referencePermitData = _buildPermitCallData(permitOwner, address(referenceToken));

        vm.recordLogs();
        (bool huffOk, ) = address(huff).call(huffPermitData);
        Vm.Log[] memory huffLogs = vm.getRecordedLogs();

        vm.recordLogs();
        (bool referenceOk, ) = address(referenceToken).call(referencePermitData);
        Vm.Log[] memory referenceLogs = vm.getRecordedLogs();

        assertFalse(huffOk, "Huff permit unexpectedly accepted nonce overflow");
        assertEq(huffOk, referenceOk, "permit nonce overflow behavior mismatch");
        _assertLogsEqual(huffLogs, referenceLogs);
        assertEq(huff.nonces(permitOwner), type(uint256).max, "Huff nonce changed on revert");
        assertEq(
            referenceToken.nonces(permitOwner),
            type(uint256).max,
            "reference nonce changed on revert"
        );
    }

    function test_permitParity() public {
        address permitOwner = vm.addr(PERMIT_PK);
        bytes memory huffPermitData = _buildPermitCallData(permitOwner, address(huff));
        bytes memory referencePermitData = _buildPermitCallData(permitOwner, address(referenceToken));
        _assertCallAndLogsEqual(huffPermitData, referencePermitData);

        assertEq(huff.nonces(permitOwner), referenceToken.nonces(permitOwner), "nonce mismatch");
        assertEq(
            huff.allowance(permitOwner, BOB),
            referenceToken.allowance(permitOwner, BOB),
            "permit allowance mismatch"
        );
    }

    function _buildPermitCallData(address permitOwner, address verifyingContract) internal returns (bytes memory) {
        uint256 value = 777;
        uint256 deadline = block.timestamp + 1 days;
        uint256 nonce = huff.nonces(permitOwner);
        bytes32 structHash = keccak256(
            abi.encode(
                keccak256("Permit(address owner,address spender,uint256 value,uint256 nonce,uint256 deadline)"),
                permitOwner,
                BOB,
                value,
                nonce,
                deadline
            )
        );
        bytes32 digest = keccak256(
            abi.encodePacked("\x19\x01", _domainSeparator(verifyingContract, block.chainid), structHash)
        );
        (uint8 v, bytes32 r, bytes32 sigS) = vm.sign(PERMIT_PK, digest);
        return abi.encodeWithSelector(
            IHuffToken.permit.selector,
            permitOwner,
            BOB,
            value,
            deadline,
            v,
            r,
            sigS
        );
    }

    function _assertCallAndLogsEqual(bytes memory huffCallData, bytes memory referenceCallData) internal {
        vm.recordLogs();
        (bool huffOk, bytes memory huffReturn) = address(huff).call(huffCallData);
        Vm.Log[] memory huffLogs = vm.getRecordedLogs();

        vm.recordLogs();
        (bool referenceOk, bytes memory referenceReturn) = address(referenceToken).call(referenceCallData);
        Vm.Log[] memory referenceLogs = vm.getRecordedLogs();

        assertEq(huffOk, referenceOk, "call success mismatch");
        assertEq(huffReturn, referenceReturn, "call return data mismatch");
        _assertLogsEqual(huffLogs, referenceLogs);
    }

    function test_transferOwnershipAndOwnerMintParity() public {
        bytes memory transferOwnerData = abi.encodeWithSelector(
            IHuffToken.transferOwnership.selector,
            ALICE
        );
        _assertCallAndLogsEqual(transferOwnerData, transferOwnerData);
        assertEq(huff.owner(), referenceToken.owner(), "new owner mismatch");

        bytes memory mintData = abi.encodeWithSelector(IHuffToken.mint.selector, BOB, 42);
        vm.recordLogs();
        vm.prank(ALICE);
        (bool huffMintOk, bytes memory huffMintReturn) = address(huff).call(mintData);
        Vm.Log[] memory huffMintLogs = vm.getRecordedLogs();

        vm.recordLogs();
        vm.prank(ALICE);
        (bool referenceMintOk, bytes memory referenceMintReturn) = address(referenceToken).call(mintData);
        Vm.Log[] memory referenceMintLogs = vm.getRecordedLogs();

        assertTrue(huffMintOk && referenceMintOk, "owner mint failed");
        assertEq(huffMintReturn, referenceMintReturn, "owner mint return data mismatch");
        _assertLogsEqual(huffMintLogs, referenceMintLogs);
        assertEq(huff.totalSupply(), referenceToken.totalSupply(), "supply mismatch");
        assertEq(huff.balanceOf(BOB), referenceToken.balanceOf(BOB), "mint balance mismatch");
    }


    function _domainSeparator(address verifyingContract, uint256 chainId) internal pure returns (bytes32) {
        return keccak256(
            abi.encode(
                keccak256(
                    "EIP712Domain(string name,string version,uint256 chainId,address verifyingContract)"
                ),
                keccak256(bytes("HuffToken")),
                keccak256(bytes("1")),
                chainId,
                verifyingContract
            )
        );
    }

    function _assertLogsEqual(Vm.Log[] memory actual, Vm.Log[] memory expected) internal {
        assertEq(actual.length, expected.length, "log count mismatch");
        for (uint256 i; i < actual.length; ++i) {
            assertEq(actual[i].topics.length, expected[i].topics.length, "topic count mismatch");
            for (uint256 j; j < actual[i].topics.length; ++j) {
                assertEq(actual[i].topics[j], expected[i].topics[j], "log topic mismatch");
            }
            assertEq(actual[i].data, expected[i].data, "log data mismatch");
        }
    }
}
