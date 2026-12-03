"""Расчёт предобработки PCM16 с теми же разрядностями, что в ПЛИС."""

from math import cos, floor, isqrt, log10, log2, pi, sin


# Задай здесь свои отсчёты, например SAMPLES = [8, 0, 0, 0, 0, 0, 0, 0].
# По умолчанию используется тот же сигнал, что и в исходном тестбенче.
SAMPLES = [(n % 37) * 113 - 2000 for n in range(400)]
FRAME_LENGTH = 400
HOP = 160
FFT_LENGTH = 512

# Настройки должны совпадать с теми, которые поданы на входы RTL.
ALPHA_Q15 = 0x7C29
WINDOW = "hamming"  # hamming, hann, rectangular
MEL_BANDS = 40
BYPASS_FIR = False
POWER_ONLY = False
FFT_UNSCALED = False
FFT_INVERSE = False
LOG_ENABLE = True
MEAN_SUB = True
VAR_NORM = True
OUTPUT_SHIFT = 0


def saturate(value, bits):
    limit = 1 << (bits - 1)
    return max(-limit, min(limit - 1, value))


def signed(value, bits):
    limit = 1 << (bits - 1)
    return (value + limit) % (2 * limit) - limit


def preemphasis(samples):
    result = []
    previous = 0
    alpha = signed(ALPHA_Q15, 16)
    for sample in samples:
        result.append(saturate(((sample << 15) - alpha * previous) >> 15, 16))
        previous = sample
    return result


def window_coefficients(length):
    if WINDOW == "rectangular" or length == 1:
        return [32768] * length
    base = 0.54 if WINDOW == "hamming" else 0.5
    if length == 400:
        intervals = 399
        indices = [min(n, intervals - n) for n in range(length)]
    else:
        # Для других длин RTL берёт ближайший индекс сетки 0…2048.
        intervals = 2048
        step = ((intervals << 16) + (length - 1) // 2) // (length - 1)
        phase = [(n * step + 32768) >> 16 for n in range(length)]
        indices = [min(n, intervals - n) for n in phase]
    return [min(32767, floor((base - (1 - base) * cos(2 * pi * n / intervals)) * 32768 + 0.5))
            for n in indices]


def fft_fixed(samples):
    if len(samples) == 1:
        return [(samples[0], 0)]

    even = fft_fixed(samples[::2])
    odd = fft_fixed(samples[1::2])
    low, high = [], []
    shift = 0 if FFT_UNSCALED else 1
    stride = 512 // len(samples)
    for k, ((ar, ai), (br, bi)) in enumerate(zip(even, odd)):
        angle = 2 * pi * (k * stride) / 512
        wr = round(cos(angle) * 65536)
        wi = round(-sin(angle) * 65536)
        if FFT_INVERSE:
            wi = -wi
        # Комплексное умножение в Q2.16, затем сложение и вычитание бабочки.
        real = signed((br * wr - bi * wi) >> 16, 27)
        imag = signed((br * wi + bi * wr) >> 16, 27)
        low.append((saturate((ar + real) >> shift, 26), saturate((ai + imag) >> shift, 26)))
        high.append((saturate((ar - real) >> shift, 26), saturate((ai - imag) >> shift, 26)))
    return low + high


def mel_filterbank(power):
    # В ПЛИС зашиты 40 треугольных фильтров HTK для 16 кГц.
    maximum_mel = 2595 * log10(1 + 8000 / 700)
    edges = [700 * (10 ** (maximum_mel * n / (41 * 2595)) - 1) for n in range(42)]
    energies = [0] * MEL_BANDS
    for k, value in enumerate(power):
        frequency = 16000 * k / FFT_LENGTH
        for band in range(min(MEL_BANDS, 40)):
            left, center, right = edges[band:band + 3]
            weight = max(0, min((frequency - left) / (center - left), (right - frequency) / (right - center)))
            weight_q15 = floor(weight * 32768 + 0.5)
            energies[band] += (value * weight_q15) >> 15
    return energies


def log2_q8(energy):
    highest_bit = max(0, energy.bit_length() - 1)
    mantissa = ((energy << 8) >> highest_bit) & 255
    fraction = floor(log2(1 + mantissa / 256) * 256 + 0.5)
    return (highest_bit << 8) + fraction


def normalize(values):
    mean = sum(values) // len(values)
    deviation = 1
    if VAR_NORM:
        variance = sum((value - mean) ** 2 for value in values) // len(values)
        deviation = max(1, isqrt(variance))

    result = []
    for value in values:
        if MEAN_SUB:
            value -= mean
        if VAR_NORM:
            magnitude = (abs(value) << 8) // deviation
            value = -magnitude if value < 0 else magnitude
        value >>= OUTPUT_SHIFT
        if VAR_NORM:
            value = max(-2048, min(2048, value))
        result.append(saturate(value, 16))
    return result


def calculate(samples):
    if not 1 <= HOP <= FRAME_LENGTH <= 400 or len(samples) < FRAME_LENGTH:
        raise ValueError("Нужны допустимые длина кадра и шаг и хотя бы один полный кадр.")
    if FFT_LENGTH not in (2, 4, 8, 16, 32, 64, 128, 256, 512) or FFT_LENGTH < FRAME_LENGTH:
        raise ValueError("Размер БПФ должен быть степенью двойки от 2 до 512 и не меньше кадра.")
    if WINDOW not in ("hamming", "hann", "rectangular") or not 1 <= MEL_BANDS <= 64:
        raise ValueError("Некорректный тип окна или число Mel-полос.")
    if any(not isinstance(value, int) or not -32768 <= value <= 32767 for value in samples):
        raise ValueError("Отсчёты должны быть целыми числами PCM16 от −32768 до 32767.")

    signal = samples if BYPASS_FIR else preemphasis(samples)
    weights = window_coefficients(FRAME_LENGTH)
    for start in range(0, len(signal) - FRAME_LENGTH + 1, HOP):
        frame = signal[start:start + FRAME_LENGTH]
        windowed = [saturate((sample * weight) >> 15, 16) for sample, weight in zip(frame, weights)]
        windowed.extend([0] * (FFT_LENGTH - FRAME_LENGTH))
        spectrum = fft_fixed(windowed)
        power = [real * real + imag * imag for real, imag in spectrum[:FFT_LENGTH // 2 + 1]]
        if POWER_ONLY:
            yield [min(65535, value) for value in power]
        else:
            energies = mel_filterbank(power)
            values = [log2_q8(value) if LOG_ENABLE else min(8388607, value) for value in energies]
            yield normalize(values)


if __name__ == "__main__":
    print("Кадр  Индекс  Значение  Hex")
    for frame_number, frame in enumerate(calculate(SAMPLES)):
        for index, value in enumerate(frame):
            print(f"{frame_number:4d}  {index:6d}  {value:8d}  0x{value & 0xffff:04X}")
