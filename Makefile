SOURCE ?= synthetic
DBT = cd dbt && DBT_PROFILES_DIR=. dbt

.PHONY: setup synthetic load build mwr app docs all clean

setup:            ## install dependencies
	pip install -r requirements.txt

synthetic:        ## generate the synthetic portfolio CSVs
	python ingest/generate_synthetic.py

load:             ## load CSVs into DuckDB raw schema (SOURCE=real for your own data)
	python ingest/load.py --source $(SOURCE)

build:            ## run every dbt model and test
	$(DBT) build

mwr:              ## money-weighted return (XIRR) in Python, checked against Excel's example
	python analysis/mwr.py --selftest && python analysis/mwr.py

app:              ## open the Streamlit dashboard at http://localhost:8501
	streamlit run app/streamlit_app.py

docs:             ## build and serve dbt docs locally
	$(DBT) docs generate && $(DBT) docs serve

all: synthetic load build mwr

clean:
	rm -f warehouse/portfolio.duckdb && rm -rf dbt/target dbt/logs
