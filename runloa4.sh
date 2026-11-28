#!/bin/bash
javac -cp "Saxon-HE-13.1.jar:xmlresolver-6.1.1.jar:." TransformHAnim.java
java  -Djdk.xml.entityExpansionLimit=10000 -cp "Saxon-HE-13.1.jar:xmlresolver-6.1.1.jar:." TransformHAnim JinLOA4Animated.x3d JinLOA4Animated_Gimbal.x3d

