.PHONY: cluster-up kubeconfig deploy run cluster-result cluster-down

k3s-up:
	@if docker inspect $(K3S_NAME) >/dev/null 2>&1; then \
		docker start $(K3S_NAME); \
	else \
		docker run -d --name $(K3S_NAME) --privileged --cgroupns=host \
			-v /sys/fs/cgroup:/sys/fs/cgroup:rw \
			-v $(K3S_DATA):/var/lib/rancher/k3s \
			--mount type=bind,src=/dev/wc,dst=/dev/wc,bind-propagation=rshared \
			-p 127.0.0.1:6443:6443 \
			$(K3S_IMAGE) server --disable=traefik --disable=servicelb --node-name wc-k3s; \
	fi

kubeconfig:
	install -d -m 700 $(dir $(KUBECONFIG_FILE))
	docker exec $(K3S_NAME) cat /etc/rancher/k3s/k3s.yaml > $(KUBECONFIG_FILE)
	chmod 600 $(KUBECONFIG_FILE)

k3s-deploy: docker-image
	$(KUBECTL) wait --for=condition=Ready node/wc-k3s --timeout=180s
	docker save $(IMAGE) | docker exec -i $(K3S_NAME) ctr -n k8s.io images import -
	$(KUBECTL) -n wc create secret generic wc-llm --from-env-file=.env --dry-run=client -o yaml | $(KUBECTL) apply -f -
	$(KUBECTL) apply -f k8s/namespace.yaml -f k8s/pvc.yaml -f k8s/prompt-configmap.yaml

k3s-run:
	$(KUBECTL) -n wc delete job wc-harness --ignore-not-found
	$(KUBECTL) apply -k k8s/
	$(KUBECTL) -n wc logs -f job/wc-harness

k3s-result:
	$(KUBECTL) -n wc wait --for=condition=complete job/wc-harness --timeout=300s
	@ls -l $(PROJECT)/writable/
	@tail -n 5 $(PROJECT)/writable/*

k3s-down:
	-docker rm -f $(K3S_NAME)
	-docker volume rm $(K3S_DATA)
