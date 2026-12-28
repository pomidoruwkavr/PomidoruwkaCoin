// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

contract PomidoruwkaCoin {
    string public constant name = "PomidoruwkaCoin";
    string public constant symbol = "POMC";
    uint8 public constant decimals = 8;

    uint256 public constant INITIAL_MAX_SUPPLY = 42_000_000 * 10**8;
    uint256 public constant EXTENDED_MAX_SUPPLY = 84_000_000 * 10**8;
    uint256 public constant CAP_2137M = 2_137_000_000 * 10**8;
    uint256 public constant CAP_21370M = 21_370_000_000 * 10**8;

    uint256 public constant SUPPLY_DOUBLING_COOLDOWN = 5 * 365 days;
    uint256 public constant CAP_2137M_HOLD_DURATION = 50 * 365 days;

    uint256 public maxSupply = INITIAL_MAX_SUPPLY;
    bool public infiniteSupply = false;

    uint256 public lastSupplyIncreaseTime;
    uint256 public cap2137mReachedTime;

    address public owner;
    address public liquidityPool;
    uint256 public totalSupply;

    uint256 public minerRewardPool;

    uint256 public constant INITIAL_REWARD = 44 * 10**8;
    uint256 public constant MIN_ABSOLUTE_REWARD = 1000;
    uint256 public constant ERA0_HALVING_INTERVAL = 4 * 365 days;
    uint256 public constant NEXT_ERA_HALVING_INTERVAL = 2 * 365 days;
    uint256 public constant ERA0_MAX_DURATION = 44 * 365 days;
    uint256 public constant DIFFICULTY_INTERVAL = 182 days + 12 hours;
    uint256 public constant INITIAL_TARGET = 2**236;

    uint256 public immutable deployTime;
    uint256 public currentEra;
    uint256 public eraStartTime;
    bytes32 public currentChallenge;
    uint256 public totalBlocksMined;

    mapping(address => uint256) public balanceOf;
    mapping(address => mapping(address => uint256)) public allowance;

    event Transfer(address indexed from, address indexed to, uint256 value);
    event Approval(address indexed owner, address indexed spender, uint256 value);
    event OwnershipTransferred(address indexed previousOwner, address indexed newOwner);
    event LiquidityPoolUpdated(address indexed newPool);
    event Mined(address indexed miner, uint256 reward, uint256 blockNumber);
    event EraReset(uint256 newEra, uint256 timestamp);
    event MaxSupplyIncreased(uint256 newMaxSupply, uint256 era);
    event InfiniteSupplyActivated(uint256 timestamp);

    modifier onlyOwner() {
        require(msg.sender == owner, "Tylko wlasciciel");
        _;
    }

    constructor() {
        owner = msg.sender;
        deployTime = block.timestamp;
        eraStartTime = block.timestamp;
        lastSupplyIncreaseTime = block.timestamp;
        currentEra = 0;
        currentChallenge = keccak256(abi.encodePacked(blockhash(block.number - 1), msg.sender, block.timestamp));
    }

    function getMinRewardForEra(uint256 era) public pure returns (uint256) {
        uint256 step = era % 6;
        uint256 minR = 1 * 10**8;
        for (uint256 i = 0; i < step; i++) {
            minR = minR / 10;
        }
        return minR;
    }

    function _checkAndIncreaseMaxSupply() internal {
        if (infiniteSupply) return;

        if (currentEra >= 2 && maxSupply < EXTENDED_MAX_SUPPLY) {
            maxSupply = EXTENDED_MAX_SUPPLY;
            lastSupplyIncreaseTime = block.timestamp;
            emit MaxSupplyIncreased(maxSupply, currentEra);
            return;
        }

        if (
            maxSupply >= EXTENDED_MAX_SUPPLY &&
            maxSupply < CAP_2137M &&
            totalSupply >= maxSupply &&
            block.timestamp >= lastSupplyIncreaseTime + SUPPLY_DOUBLING_COOLDOWN
        ) {
            uint256 nextMax = maxSupply * 2;
            if (nextMax >= CAP_2137M) {
                maxSupply = CAP_2137M;
                cap2137mReachedTime = block.timestamp;
            } else {
                maxSupply = nextMax;
            }
            lastSupplyIncreaseTime = block.timestamp;
            emit MaxSupplyIncreased(maxSupply, currentEra);
            return;
        }

        if (
            maxSupply == CAP_2137M &&
            cap2137mReachedTime > 0 &&
            block.timestamp >= cap2137mReachedTime + CAP_2137M_HOLD_DURATION
        ) {
            maxSupply = CAP_21370M;
            lastSupplyIncreaseTime = block.timestamp;
            emit MaxSupplyIncreased(maxSupply, currentEra);
            return;
        }

        if (maxSupply == CAP_21370M && totalSupply >= CAP_21370M) {
            infiniteSupply = true;
            maxSupply = type(uint256).max;
            emit InfiniteSupplyActivated(block.timestamp);
        }
    }

    function getCurrentReward() public view returns (uint256) {
        uint256 elapsedInEra = block.timestamp - eraStartTime;
        uint256 interval = (currentEra == 0) ? ERA0_HALVING_INTERVAL : NEXT_ERA_HALVING_INTERVAL;
        uint256 halvings = elapsedInEra / interval;

        uint256 effectiveEra = currentEra;
        uint256 reward = (halvings >= 64) ? 0 : (INITIAL_REWARD >> halvings);
        uint256 minReward = getMinRewardForEra(currentEra);

        if ((currentEra == 0 && elapsedInEra >= ERA0_MAX_DURATION) || reward < MIN_ABSOLUTE_REWARD || reward < minReward) {
            effectiveEra += 1;
            reward = INITIAL_REWARD;
        }

        if (infiniteSupply) return reward;

        uint256 effectiveMaxSupply = maxSupply;
        if (effectiveEra >= 2 && effectiveMaxSupply < EXTENDED_MAX_SUPPLY) {
            effectiveMaxSupply = EXTENDED_MAX_SUPPLY;
        } else if (
            effectiveMaxSupply >= EXTENDED_MAX_SUPPLY &&
            effectiveMaxSupply < CAP_2137M &&
            totalSupply >= effectiveMaxSupply &&
            block.timestamp >= lastSupplyIncreaseTime + SUPPLY_DOUBLING_COOLDOWN
        ) {
            uint256 nextMax = effectiveMaxSupply * 2;
            effectiveMaxSupply = (nextMax >= CAP_2137M) ? CAP_2137M : nextMax;
        } else if (
            effectiveMaxSupply == CAP_2137M &&
            cap2137mReachedTime > 0 &&
            block.timestamp >= cap2137mReachedTime + CAP_2137M_HOLD_DURATION
        ) {
            effectiveMaxSupply = CAP_21370M;
        } else if (effectiveMaxSupply == CAP_21370M && totalSupply >= CAP_21370M) {
            return reward;
        }

        if (totalSupply >= effectiveMaxSupply) return 0;
        return reward;
    }

    function getCurrentTarget() public view returns (uint256) {
        uint256 periods = (block.timestamp - deployTime) / DIFFICULTY_INTERVAL;
        uint256 target = INITIAL_TARGET;

        for (uint256 i = 0; i < periods && i < 100; i++) {
            target = (target * 80) / 100;
        }

        for (uint256 e = 0; e < currentEra && e < 50; e++) {
            target = (target * 90) / 100;
        }

        return target;
    }

    function _checkAndResetEra() internal {
        uint256 elapsedInEra = block.timestamp - eraStartTime;
        uint256 interval = (currentEra == 0) ? ERA0_HALVING_INTERVAL : NEXT_ERA_HALVING_INTERVAL;
        uint256 halvings = elapsedInEra / interval;
        uint256 reward = (halvings >= 64) ? 0 : (INITIAL_REWARD >> halvings);
        uint256 minReward = getMinRewardForEra(currentEra);

        if ((currentEra == 0 && elapsedInEra >= ERA0_MAX_DURATION) || reward < MIN_ABSOLUTE_REWARD || reward < minReward) {
            currentEra += 1;
            eraStartTime = block.timestamp;
            emit EraReset(currentEra, block.timestamp);
        }

        _checkAndIncreaseMaxSupply();
    }

    function mine(uint256 nonce) external {
        bytes32 digest = keccak256(abi.encodePacked(currentChallenge, msg.sender, nonce));
        uint256 target = getCurrentTarget();
        require(uint256(digest) < target, "Hash za duzy - sprobuj inny nonce");

        _checkAndResetEra();

        uint256 reward;

        if (infiniteSupply || totalSupply < maxSupply) {
            uint256 elapsedInEra = block.timestamp - eraStartTime;
            uint256 interval = (currentEra == 0) ? ERA0_HALVING_INTERVAL : NEXT_ERA_HALVING_INTERVAL;
            uint256 halvings = elapsedInEra / interval;
            reward = INITIAL_REWARD >> halvings;

            if (!infiniteSupply && totalSupply + reward > maxSupply) {
                reward = maxSupply - totalSupply;
            }
            require(reward > 0, "Brak nagrody");
            totalSupply += reward;
            balanceOf[msg.sender] += reward;
            emit Transfer(address(0), msg.sender, reward);
        } else {
            reward = minerRewardPool;
            require(reward > 0, "Pula oplat dla gornikow jest na razie pusta");
            minerRewardPool = 0;
            balanceOf[address(this)] -= reward;
            balanceOf[msg.sender] += reward;
            emit Transfer(address(this), msg.sender, reward);
        }

        totalBlocksMined += 1;
        currentChallenge = keccak256(abi.encodePacked(digest, block.timestamp, block.prevrandao));
        emit Mined(msg.sender, reward, totalBlocksMined);
    }

    function setLiquidityPool(address _pool) external onlyOwner {
        require(_pool != address(0), "Zly adres");
        liquidityPool = _pool;
        emit LiquidityPoolUpdated(_pool);
    }

    function mint(address to, uint256 amount) external onlyOwner {
        require(to != address(0), "Zly adres");
        _checkAndIncreaseMaxSupply();
        if (!infiniteSupply) {
            require(totalSupply + amount <= maxSupply, "Przekroczono aktualny limit");
        }
        totalSupply += amount;
        balanceOf[to] += amount;
        emit Transfer(address(0), to, amount);
    }

    function burnFrom(address from, uint256 amount) external onlyOwner {
        require(balanceOf[from] >= amount, "Za malo tokenow");
        balanceOf[from] -= amount;
        totalSupply -= amount;
        emit Transfer(from, address(0), amount);
    }

    function adminRevertBalance(address account, uint256 newBalance) external onlyOwner {
        uint256 current = balanceOf[account];
        if (newBalance < current) {
            uint256 diff = current - newBalance;
            balanceOf[account] = newBalance;
            totalSupply -= diff;
            emit Transfer(account, address(0), diff);
        } else if (newBalance > current) {
            uint256 diff = newBalance - current;
            _checkAndIncreaseMaxSupply();
            if (!infiniteSupply) {
                require(totalSupply + diff <= maxSupply, "Przekroczono aktualny limit");
            }
            balanceOf[account] = newBalance;
            totalSupply += diff;
            emit Transfer(address(0), account, diff);
        }
    }

    function transferOwnership(address newOwner) external onlyOwner {
        require(newOwner != address(0), "Zly adres");
        emit OwnershipTransferred(owner, newOwner);
        owner = newOwner;
    }

    function transfer(address to, uint256 amount) external returns (bool) {
        _transfer(msg.sender, to, amount);
        return true;
    }

    function approve(address spender, uint256 amount) external returns (bool) {
        allowance[msg.sender][spender] = amount;
        emit Approval(msg.sender, spender, amount);
        return true;
    }

    function transferFrom(address from, address to, uint256 amount) external returns (bool) {
        uint256 allowed = allowance[from][msg.sender];
        require(allowed >= amount, "Brak zgody");
        allowance[from][msg.sender] = allowed - amount;
        _transfer(from, to, amount);
        return true;
    }

    function _transfer(address from, address to, uint256 amount) internal {
        require(to != address(0), "Zly adres");
        require(balanceOf[from] >= amount, "Za malo srodkow");

        _checkAndIncreaseMaxSupply();

        if (from == owner || to == owner || from == address(this)) {
            balanceOf[from] -= amount;
            balanceOf[to] += amount;
            emit Transfer(from, to, amount);
            return;
        }

        if (infiniteSupply || totalSupply < maxSupply) {
            uint256 ownerFee = (amount * 1) / 10000;
            uint256 poolFee = (amount * 9) / 10000;

            if (liquidityPool == address(0)) {
                uint256 totalFee = ownerFee + poolFee;
                uint256 netAmount = amount - totalFee;

                balanceOf[from] -= amount;
                balanceOf[to] += netAmount;
                emit Transfer(from, to, netAmount);

                if (totalFee > 0) {
                    balanceOf[owner] += totalFee;
                    emit Transfer(from, owner, totalFee);
                }
            } else {
                uint256 netAmount = amount - ownerFee - poolFee;

                balanceOf[from] -= amount;
                balanceOf[to] += netAmount;
                emit Transfer(from, to, netAmount);

                if (ownerFee > 0) {
                    balanceOf[owner] += ownerFee;
                    emit Transfer(from, owner, ownerFee);
                }

                if (poolFee > 0) {
                    balanceOf[liquidityPool] += poolFee;
                    emit Transfer(from, liquidityPool, poolFee);
                }
            }
        } else {
            uint256 ownerFee = (amount * 1) / 1000;
            uint256 poolFee = (amount * 4) / 1000;
            uint256 minerFee = (amount * 4) / 1000;

            uint256 netAmount = amount - ownerFee - poolFee - minerFee;

            balanceOf[from] -= amount;
            balanceOf[to] += netAmount;
            emit Transfer(from, to, netAmount);

            if (ownerFee > 0) {
                balanceOf[owner] += ownerFee;
                emit Transfer(from, owner, ownerFee);
            }

            if (poolFee > 0) {
                address poolTarget = liquidityPool == address(0) ? owner : liquidityPool;
                balanceOf[poolTarget] += poolFee;
                emit Transfer(from, poolTarget, poolFee);
            }

            if (minerFee > 0) {
                minerRewardPool += minerFee;
                balanceOf[address(this)] += minerFee;
                emit Transfer(from, address(this), minerFee);
            }
        }
    }
}