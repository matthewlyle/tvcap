# Third-party notices

TVCap.app ships with the software below. Each keeps its own licence. The packages are inside
the app under `Contents/Resources/python/lib/python3.13/site-packages`, most with their licence text in their `.dist-info` folder.

| Package | Version | Licence |
|---|---|---|
| [CPython](https://www.python.org) (via [python-build-standalone](https://github.com/astral-sh/python-build-standalone)) | 3.13 | PSF-2.0 |
| [aiohappyeyeballs](https://pypi.org/project/aiohappyeyeballs/) | 2.7.1 | PSF-2.0 |
| [aiohttp](https://pypi.org/project/aiohttp/) | 3.14.5 | Apache-2.0 AND MIT |
| [aiosignal](https://pypi.org/project/aiosignal/) | 1.4.0 | Apache-2.0 |
| [annotated-types](https://pypi.org/project/annotated-types/) | 0.8.0 | MIT |
| [attrs](https://pypi.org/project/attrs/) | 26.1.0 | MIT |
| [certifi](https://pypi.org/project/certifi/) | 2026.11.20 | MPL-2.0 |
| [cffi](https://pypi.org/project/cffi/) | 2.1.1 | MIT-0 |
| [chacha20poly1305-reuseable](https://pypi.org/project/chacha20poly1305-reuseable/) | 0.13.2 | Apache-2.0 OR BSD-3-Clause |
| [charset-normalizer](https://pypi.org/project/charset-normalizer/) | 3.5.3 | MIT |
| [cryptography](https://pypi.org/project/cryptography/) | 51.0.1 | Apache-2.0 OR BSD-3-Clause |
| [frozenlist](https://pypi.org/project/frozenlist/) | 1.8.0 | Apache-2.0 |
| [idna](https://pypi.org/project/idna/) | 3.22 | BSD-3-Clause |
| [ifaddr](https://pypi.org/project/ifaddr/) | 0.2.0 | MIT |
| [miniaudio](https://pypi.org/project/miniaudio/) | 1.73 | MIT |
| [multidict](https://pypi.org/project/multidict/) | 7.2.1 | Apache-2.0 |
| [propcache](https://pypi.org/project/propcache/) | 0.5.4 | Apache-2.0 |
| [protobuf](https://pypi.org/project/protobuf/) | 7.37.0 | BSD-3-Clause |
| [pyatv](https://pypi.org/project/pyatv/) | 0.18.0 | MIT |
| [pycparser](https://pypi.org/project/pycparser/) | 3.12 | BSD-3-Clause |
| [pydantic](https://pypi.org/project/pydantic/) | 2.14.4 | MIT |
| [pydantic_core](https://pypi.org/project/pydantic_core/) | 2.50.5 | MIT |
| [requests](https://pypi.org/project/requests/) | 2.34.2 | Apache-2.0 |
| [six](https://pypi.org/project/six/) | 1.17.0 | MIT |
| [srptools](https://pypi.org/project/srptools/) | 1.0.1 | BSD-3-Clause |
| [tabulate](https://pypi.org/project/tabulate/) | 0.10.0 | MIT |
| [tinytag](https://pypi.org/project/tinytag/) | 2.3.2 | MIT |
| [typing-inspection](https://pypi.org/project/typing-inspection/) | 0.4.5 | MIT |
| [typing_extensions](https://pypi.org/project/typing_extensions/) | 4.16.0 | PSF-2.0 |
| [urllib3](https://pypi.org/project/urllib3/) | 2.8.0 | MIT |
| [yarl](https://pypi.org/project/yarl/) | 1.25.1 | Apache-2.0 |
| [zeroconf](https://pypi.org/project/zeroconf/) | 0.154.1 | LGPL-2.1-or-later |

zeroconf is LGPL: it is an unmodified, separate Python module inside the app bundle, and can be replaced there with another build.

The remote is [pyatv](https://pyatv.dev); the rest are what it depends on. `Resources/requirements.txt` pins them, and `make-python.sh` assembles the bundle.
