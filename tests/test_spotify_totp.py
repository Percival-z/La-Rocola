"""Pruebas del generador de tokens de Spotify (tools/spotify_totp.py).

`totp()` se valida contra los vectores oficiales del RFC 6238 (HMAC-SHA-1);
`transform()` y el parser del secret se validan con casos conocidos. No se hace
ninguna petición de red: todo es determinista.
"""

from __future__ import annotations

import re

import pytest

import spotify_totp


# --------------------------------------------------------------------- transform()

def test_transform_es_determinista():
    assert spotify_totp.transform("abc123") == spotify_totp.transform("abc123")


def test_transform_solo_digitos_ascii():
    out = spotify_totp.transform("some secret value")
    assert out  # no vacío
    assert all(0x30 <= b <= 0x39 for b in out)
    # cada carácter produce al menos un dígito
    assert len(out) >= len("some secret value")


def test_transform_xor_conocido():
    # 'A' = 65; posición 0 -> 65 ^ (0 % 33 + 9) = 65 ^ 9 = 72 -> b"72"
    assert spotify_totp.transform("A") == b"72"


# ------------------------------------------------------------------------- totp()

RFC_KEY = b"12345678901234567890"

# Vectores del RFC 6238, Apéndice B (SHA-1, 8 dígitos).
RFC_6238_VECTORS = [
    (59, "94287082"),
    (1111111109, "07081804"),
    (1111111111, "14050471"),
    (1234567890, "89005924"),
    (2000000000, "69279037"),
    (20000000000, "65353130"),
]


@pytest.mark.parametrize("epoch, esperado", RFC_6238_VECTORS)
def test_totp_rfc6238_8_digitos(epoch, esperado):
    assert spotify_totp.totp(RFC_KEY, epoch * 1000, period=30, digits=8) == esperado


@pytest.mark.parametrize("epoch, esperado8", RFC_6238_VECTORS)
def test_totp_rfc6238_6_digitos(epoch, esperado8):
    assert spotify_totp.totp(RFC_KEY, epoch * 1000, period=30, digits=6) == esperado8[-6:]


def test_totp_formato():
    code = spotify_totp.totp(b"k" * 20, 1_700_000_000_000, 30, 6)
    assert re.fullmatch(r"\d{6}", code)


# ------------------------------------------------------- parser del secret (regex)

def test_secret_regex_extrae_valor_y_version():
    js = r"var x={secret:'AbC\'dE',version:61},y=1;"
    m = spotify_totp.SECRET_RE.search(js)
    assert m is not None
    assert m.group("s") == r"AbC\'dE"
    assert m.group(3) == "61"


def test_secret_regex_sin_coincidencia():
    assert spotify_totp.SECRET_RE.search("nada por aquí") is None
