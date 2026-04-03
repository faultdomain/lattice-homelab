#!/bin/bash
rsync -az --delete ../lattice-homelab/ ubuntu@10.0.0.131:~/lattice-homelab/
