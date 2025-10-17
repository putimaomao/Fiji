// === GUV Ring CV Quantification (v9 - Final) ===
// Author: Zhicheng Cui + ChatGPT (2025-10-16)
// Purpose: Batch quantification of GUV ring coefficient of variation (CV)
//          using Cy5 (membrane) and EGFP (signal) channels.

// --- PARAMETERS ---
guv_min_size     = 1000;          // minimum GUV area (pixels)
guv_circularity  = "0.5-1.0";    // round GUVs only
ring_thickness   = 10;            // ring width in pixels
rolling_radius   = 15;           // background subtraction radius
save_results     = true;         // save results & overlays
save_overlays    = true;         // save overlay images (optional)
shrink_pixels    = 12;         // NEW: Number of pixels to shrink the GUV mask by. Set to 0 to disable.

// --- HELPER FUNCTIONS ---
function arrayMean(arr) {
    n = arr.length;
    if (n == 0) return 0;
    sum = 0;
    for (idx=0; idx<n; idx++) sum += arr[idx];
    return sum / n;
}

function cleanArray(arr) {
    clean = newArray();
    for (i=0; i<arr.length; i++) {
        if (isNaN(arr[i]) == false) {
            clean = Array.concat(clean, newArray(arr[i]));
        }
    }
    return clean;
}

// --- MAIN ---
membraneDir = getDirectory("Choose folder with Cy5 (membrane) images");
signalDir   = getDirectory("Choose folder with EGFP (signal) images");
outputDir   = getDirectory("Choose output folder");

membraneList = getFileList(membraneDir);

// Summary arrays
summaryNames = newArray();
summaryGUVArea = newArray();
summaryMeanMembrane = newArray();
summaryRingCV = newArray();

for (i=0; i<membraneList.length; i++) {
    if (endsWith(membraneList[i], "Cy5.tif")) {

        baseName = replace(membraneList[i], "Cy5.tif", "");
        signalName = baseName + "EGFP.tif";
        signalPath = signalDir + signalName;

        if (!File.exists(signalPath)) {
            print(" No matching EGFP file for " + membraneList[i]);
            continue;
        }

        print("Processing: " + baseName);

        // --- Step 1: Detect GUVs from membrane channel ---
        open(membraneDir + membraneList[i]);
        rename("membrane");
        run("Duplicate...", "title=membrane-for-mask");
        run("Enhance Contrast", "saturated=0.35 normalize equalize");
        run("Subtract Background...", "rolling="+rolling_radius);
        run("Gaussian Blur...", "sigma=4");
        setAutoThreshold("Otsu dark no-reset");
        run("Convert to Mask");
        run("Fill Holes");
        run("Watershed");
        saveAs("Tiff", outputDir + baseName + "_debug_mask.tif");
        roiManager("Reset");
        run("Analyze Particles...", "size="+guv_min_size+"-Infinity circularity="+guv_circularity+" add");
        nGUV = roiManager("count");
        close("membrane-for-mask");

        if (nGUV == 0) {
            print(" No GUVs detected in " + membraneList[i]);
            close("membrane");
            continue;
        }

        print(" Detected " + nGUV + " GUVs.");

        // --- Step 2: Prepare signal channel ---
        open(signalPath);
        rename("signal");
        run("Subtract Background...", "rolling="+rolling_radius);

        // Arrays for storing per-GUV results
        guvSize          = newArray(nGUV);
        ringMeanMembrane  = newArray(nGUV);
        guvRingCV        = newArray(nGUV);
        ringstdMembrane   = newArray(nGUV);

        // --- Step 3: Per-GUV analysis ---
        for (g=0; g<nGUV; g++) {
            selectWindow("membrane");
            roiManager("Select", g);
            getStatistics(area, mean, min, max, std);
            guvSize[g] = area;
            
        // --- NEW: Shrink the ROI if shrink_pixels > 0 ---
        if (shrink_pixels > 0) {
            run("Enlarge...", "enlarge=-"+shrink_pixels);
        }
		roiManager("Update")
        // Create ring ROI
        run("Make Band...", "band=" + ring_thickness);
        roiManager("Add");
        roiManager("Select", nGUV+g);
        roiManager("Rename", "GUV_" + (g+1) + "_ring");

        // Measure signal intensity in the ring
        selectWindow("signal");
        roiManager("Select", nGUV+g);
        getStatistics(area_ring, mean_ring, min_ring, max_ring, std_ring);
        if (mean_ring > 0)
            cvVal = std_ring / mean_ring;
        else
            cvVal = 0;

        guvRingCV[g] = cvVal;
        ringMeanMembrane[g] = mean_ring;
        ringstdMembrane[g] = std_ring;
    }

        // --- Step 4: Save per-image results ---
        if (save_results) {
            run("Clear Results");
            for (g=0; g<nGUV; g++) {
                setResult("GUV_ID", g, g+1+nGUV);
                setResult("GUV_Area_pixels", g, guvSize[g]);
                setResult("Ring_Mean_Intensity", g, ringMeanMembrane[g]);
                setResult("Ring_std_Intensity", g, ringstdMembrane[g]);
                setResult("Ring_CV", g, guvRingCV[g]);
            }
            saveAs("Results", outputDir + baseName + "_ring_CV_results.csv");
            roiManager("Save", outputDir + baseName + "_Ring_ROIs.zip");
        }

        // --- Step 5: Optional overlay images for QC ---
        if (save_overlays) {
            selectWindow("membrane");
            run("RGB Color");
            roiManager("Show All with labels");
            saveAs("Tiff", outputDir + baseName + "_GUVs_overlay.tif");

            selectWindow("signal");
            run("RGB Color");
            roiManager("Show All with labels");
            saveAs("Tiff", outputDir + baseName + "_signal_overlay.tif");
        }

        // --- Step 6: Add to summary ---
        summaryNames        = Array.concat(summaryNames, newArray(baseName));
        summaryGUVArea      = Array.concat(summaryGUVArea, newArray(arrayMean(cleanArray(guvSize))));
        summaryMeanMembrane = Array.concat(summaryMeanMembrane, newArray(arrayMean(cleanArray(ringMeanMembrane))));
        summaryRingCV       = Array.concat(summaryRingCV, newArray(arrayMean(cleanArray(guvRingCV))));

        // Cleanup
        close("*");
        roiManager("Reset");
        run("Clear Results");
    }
}

print(" Analysis complete! Summary and ROI files saved to: " + outputDir);