# Tiny fixture image for the xxMake docker smoke tests.
FROM docker.io/library/alpine:3.24

RUN echo "hello from xxmake" > /hello.txt

USER 65534
CMD ["cat", "/hello.txt"]
