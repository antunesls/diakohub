"""Confere amostras sintéticas e renderiza prévias. Requer pymupdf e Pillow.

Uso: uv run --with pymupdf --with pillow python tool/conferir_amostras_relatorios.py <pasta>
Não substitui impressão física, leitura óptica de QR ou homologação do usuário.
"""
import json
import re
import sys
from pathlib import Path

import pymupdf
from PIL import Image, ImageDraw, ImageOps


def conferir(pasta: Path):
    especiais = {"certificado-sem-logo", "etiquetas-bazar", "etiquetas-patrimonio"}
    resumos = []
    miniaturas = []
    for arquivo in sorted(pasta.glob("*.pdf")):
        doc = pymupdf.open(arquivo)
        for numero, pagina in enumerate(doc, 1):
            texto = re.sub(r"\s+", " ", pagina.get_text())
            if arquivo.stem not in especiais:
                assert "Igreja Diakonia Tulipas" in texto, (arquivo.name, numero, "igreja")
                assert "DiakoHub" in texto, (arquivo.name, numero, "sistema")
                assert f"Página {numero} de {len(doc)}" in texto, (arquivo.name, numero, "paginação")
                if numero == 1:
                    assert "Emitido em: 01/12/2026 15:30 UTC" in texto, (arquivo.name, "emissão")
                    assert "Filtros:" in texto, (arquivo.name, "filtros")
            for bloco in pagina.get_text("blocks"):
                x0, y0, x1, y1 = bloco[:4]
                assert x0 >= -0.5 and y0 >= -0.5 and x1 <= pagina.rect.width + 0.5 and y1 <= pagina.rect.height + 0.5, (arquivo.name, numero, "texto fora da página", bloco[:4])
        if arquivo.stem in especiais:
            texto = " ".join(p.get_text() for p in doc)
            assert "Igreja Diakonia Tulipas" in texto, (arquivo.name, "origem")
        marcadores = {"ata": "Último encaminhamento", "conferencia": "Última observação preservada",
                      "escala-paisagem": "Fim da nota da escala", "escala-retrato": "Fim da nota da escala"}
        if arquivo.stem in marcadores:
            completo = re.sub(r"\s+", " ", " ".join(p.get_text() for p in doc))
            assert marcadores[arquivo.stem] in completo, (arquivo.name, "último trecho das observações")
        if arquivo.stem.startswith("etiquetas-"):
            assert len(doc) == 2, (arquivo.name, "grade de 25 etiquetas")
        if arquivo.stem == "membros-vazio-sem-logo":
            assert len(doc) == 1 and not doc[0].get_images(), "fallback sem logo"
        elif arquivo.stem not in especiais:
            assert doc[0].get_images(), (arquivo.name, "logo incorporado")
        pix = doc[0].get_pixmap(matrix=pymupdf.Matrix(1, 1), alpha=False)
        pix.save(pasta / f"{arquivo.stem}-primeira.png")
        if len(doc) > 1:
            doc[-1].get_pixmap(alpha=False).save(pasta / f"{arquivo.stem}-ultima.png")
        imagem = Image.frombytes("RGB", (pix.width, pix.height), pix.samples)
        miniatura = Image.new("RGB", (400, 590), "#eeeeee")
        miniatura.paste(ImageOps.contain(imagem, (384, 550)), (8, 30))
        ImageDraw.Draw(miniatura).text((8, 8), f"{arquivo.stem} ({len(doc)} pág.)", fill="black")
        miniaturas.append(miniatura)
        resumos.append({"arquivo": arquivo.name, "paginas": len(doc), "verificacao": "aprovada"})
    assert resumos, "Nenhuma amostra PDF encontrada"
    contato = Image.new("RGB", (1200, 590 * ((len(miniaturas) + 2) // 3)), "white")
    for indice, imagem in enumerate(miniaturas):
        contato.paste(imagem, ((indice % 3) * 400, (indice // 3) * 590))
    contato.save(pasta / "contato.png")
    (pasta / "verificacao.json").write_text(json.dumps(resumos, ensure_ascii=False, indent=2), encoding="utf-8")
    print(json.dumps(resumos, ensure_ascii=False, indent=2))


if __name__ == "__main__":
    if len(sys.argv) != 2:
        raise SystemExit("Informe a pasta de amostras")
    conferir(Path(sys.argv[1]))
