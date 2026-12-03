from pathlib import Path
from plotly.offline import get_plotlyjs

# Save Plotly locally so the charts work without internet during class.
folder = Path(__file__).parent / 'static'
folder.mkdir(exist_ok=True)
(folder / 'plotly.min.js').write_text(get_plotlyjs(), encoding='utf-8')
print('Chart files are ready. Run python app.py next.')
