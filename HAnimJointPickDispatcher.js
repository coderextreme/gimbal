/* External X3D Script implementation. No ECMAScript is embedded in the X3D XML.
 * The XSLT supplies jointNames and hierarchy index arrays as initializeOnly fields.
 * This is deliberately a small dispatcher hook; connect selection to the gimbal
 * controller's select(index)/toggle(index) implementation when integrating it.
 */
var selectedIndex = -1;

function initialize() {
    if (typeof jointNames === 'undefined' || jointNames.length === 0) {
        Browser.println('[HAnimJointPickDispatcher] No joints supplied.');
        return;
    }
    Browser.println('[HAnimJointPickDispatcher] Ready: ' + jointNames.length + ' joints.');
}

function set_pickIndex(index, timestamp) {
    if (index < 0 || index >= jointNames.length) {
        Browser.println('[HAnimJointPickDispatcher] Ignoring out-of-range joint index: ' + index);
        return;
    }
    selectedIndex = index;
    Browser.println('[HAnimJointPickDispatcher] Selected ' + jointNames[index] + ' (' + index + ')');
    // Integration point: call the existing controller's select(index) or toggle(index).
}
