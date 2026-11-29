"""Integer model of the pin-visible fixed-point operations."""


def signed(value, bits):
    value &= (1 << bits) - 1
    return value - (1 << bits) if value & (1 << (bits - 1)) else value


def mac_step(a, b, accumulator, use_mac, saturate):
    exact = signed(a, 8) * signed(b, 8) + (accumulator if use_mac else 0)
    minimum, maximum = -(1 << 23), (1 << 23) - 1
    overflow = exact < minimum or exact > maximum
    if saturate:
        return min(maximum, max(minimum, exact)), overflow
    return signed(exact, 24), overflow


def format_result(accumulator, config):
    value = accumulator >> (config & 31)
    if config & 32:
        value = max(0, value)
    if config & 128:
        value = min(127, max(-128, value))
    return value
