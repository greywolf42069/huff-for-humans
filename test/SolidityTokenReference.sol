// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.28;

/// @notice Independent behavioral oracle for SimpleHuffToken tests only.
/// @dev This is deliberately not imported by production Huff code. Variable
///      order mirrors the documented storage layout so vm.load can cross-check
///      both implementations. Revert strings are not part of the comparison.
contract SolidityTokenReference {
    uint256 public totalSupply;                                      // slot 0
    mapping(address => uint256) public balanceOf;                    // slot 1
    mapping(address => mapping(address => uint256)) public allowance; // slot 2
    address public owner;                                            // slot 3
    mapping(address => uint256) public nonces;                       // slot 4
    bytes32 private _cachedDomainSeparator;                          // slot 5
    uint256 private _cachedChainId;                                  // slot 6

    bytes32 private constant DOMAIN_TYPEHASH =
        keccak256("EIP712Domain(string name,string version,uint256 chainId,address verifyingContract)");
    bytes32 private constant PERMIT_TYPEHASH =
        keccak256("Permit(address owner,address spender,uint256 value,uint256 nonce,uint256 deadline)");
    bytes32 private constant NAME_HASH = keccak256("HuffToken");
    bytes32 private constant VERSION_HASH = keccak256("1");
    uint256 private constant MAX_UINT = type(uint256).max;

    event Transfer(address indexed from, address indexed to, uint256 value);
    event Approval(address indexed owner, address indexed spender, uint256 value);
    event OwnershipTransferred(address indexed previousOwner, address indexed newOwner);

    constructor() {
        owner = msg.sender;
        _cachedChainId = block.chainid;
        _cachedDomainSeparator = _buildDomainSeparator();
    }

    function name() external pure returns (string memory) { return "HuffToken"; }
    function symbol() external pure returns (string memory) { return "HUFF"; }
    function decimals() external pure returns (uint8) { return 18; }

    function DOMAIN_SEPARATOR() public view returns (bytes32) {
        return block.chainid == _cachedChainId
            ? _cachedDomainSeparator
            : _buildDomainSeparator();
    }

    function transfer(address to, uint256 amount) external returns (bool) {
        require(to != address(0), "zero recipient");
        uint256 fromBalance = balanceOf[msg.sender];
        require(fromBalance >= amount, "balance");
        unchecked { balanceOf[msg.sender] = fromBalance - amount; }
        balanceOf[to] += amount;
        emit Transfer(msg.sender, to, amount);
        return true;
    }

    function approve(address spender, uint256 amount) external returns (bool) {
        require(spender != address(0), "zero spender");
        allowance[msg.sender][spender] = amount;
        emit Approval(msg.sender, spender, amount);
        return true;
    }

    function transferFrom(address from, address to, uint256 amount) external returns (bool) {
        require(from != address(0) && to != address(0), "zero address");
        uint256 allowed = allowance[from][msg.sender];
        if (allowed != MAX_UINT) {
            require(allowed >= amount, "allowance");
            unchecked { allowance[from][msg.sender] = allowed - amount; }
        }
        uint256 fromBalance = balanceOf[from];
        require(fromBalance >= amount, "balance");
        unchecked { balanceOf[from] = fromBalance - amount; }
        balanceOf[to] += amount;
        emit Transfer(from, to, amount);
        return true;
    }

    function mint(address to, uint256 amount) external {
        require(msg.sender == owner, "owner");
        require(to != address(0), "zero recipient");
        totalSupply += amount;
        balanceOf[to] += amount;
        emit Transfer(address(0), to, amount);
    }

    function burn(uint256 amount) external {
        uint256 fromBalance = balanceOf[msg.sender];
        require(fromBalance >= amount, "balance");
        unchecked { balanceOf[msg.sender] = fromBalance - amount; }
        totalSupply -= amount;
        emit Transfer(msg.sender, address(0), amount);
    }

    function burnFrom(address from, uint256 amount) external {
        require(from != address(0), "zero source");
        uint256 allowed = allowance[from][msg.sender];
        if (allowed != MAX_UINT) {
            require(allowed >= amount, "allowance");
            unchecked { allowance[from][msg.sender] = allowed - amount; }
        }
        uint256 fromBalance = balanceOf[from];
        require(fromBalance >= amount, "balance");
        unchecked { balanceOf[from] = fromBalance - amount; }
        totalSupply -= amount;
        emit Transfer(from, address(0), amount);
    }

    function transferOwnership(address newOwner) external {
        require(msg.sender == owner, "owner");
        require(newOwner != address(0), "zero owner");
        address oldOwner = owner;
        owner = newOwner;
        emit OwnershipTransferred(oldOwner, newOwner);
    }

    function permit(
        address permitOwner,
        address spender,
        uint256 value,
        uint256 deadline,
        uint8 v,
        bytes32 r,
        bytes32 s
    ) external {
        require(permitOwner != address(0) && spender != address(0), "zero address");
        require(block.timestamp <= deadline, "expired");
        uint256 nonce = nonces[permitOwner];
        nonces[permitOwner] = nonce + 1;
        bytes32 structHash = keccak256(
            abi.encode(PERMIT_TYPEHASH, permitOwner, spender, value, nonce, deadline)
        );
        bytes32 digest = keccak256(
            abi.encodePacked("\x19\x01", DOMAIN_SEPARATOR(), structHash)
        );
        address signer = ecrecover(digest, v, r, s);
        require(signer == permitOwner, "signature");
        allowance[permitOwner][spender] = value;
        emit Approval(permitOwner, spender, value);
    }

    function _buildDomainSeparator() private view returns (bytes32) {
        return keccak256(
            abi.encode(
                DOMAIN_TYPEHASH,
                NAME_HASH,
                VERSION_HASH,
                block.chainid,
                address(this)
            )
        );
    }
}
