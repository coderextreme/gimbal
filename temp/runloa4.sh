#!/bin/bash
javac -cp "Saxon-HE-13.1.jar:xmlresolver-6.1.1.jar:." TransformHAnim.java
java  -Djdk.xml.entityExpansionLimit=10000 -cp "Saxon-HE-13.1.jar:xmlresolver-6.1.1.jar:." TransformHAnim JinLOA4Animated.x3d JinLOA4Animated_Gimbal.x3d
java  -Djdk.xml.entityExpansionLimit=10000 -cp "Saxon-HE-13.1.jar:xmlresolver-6.1.1.jar:." TransformHAnim AllBonesLOA5SkeletonsInlineAnimation.x3d AllBonesLOA5SkeletonsInlineAnimation_Gimbal.x3d
java  -Djdk.xml.entityExpansionLimit=10000 -cp "Saxon-HE-13.1.jar:xmlresolver-6.1.1.jar:." TransformHAnim ~/www.web3d.org/x3d/content/examples/HumanoidAnimation/Characters/JinLOA1.x3d JinLOA1_Gimbal.x3d
