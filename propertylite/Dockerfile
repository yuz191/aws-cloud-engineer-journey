# Docker's official image, from AWS's mirror. The pipeline once failed pulling
# from Docker Hub (401), and ECR Public doesn't have that problem.
FROM public.ecr.aws/docker/library/python:3.12-slim
WORKDIR /app
COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt
COPY app.py rets_property_sample.csv ./
# The pipeline passes the commit SHA so /health shows which build is live.
ARG APP_VERSION=dev
ENV APP_VERSION=$APP_VERSION
EXPOSE 8080
CMD ["python3", "app.py"]
